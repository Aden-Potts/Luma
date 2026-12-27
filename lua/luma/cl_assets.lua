local limits=Luma.Limits
local folder="luma/v1/"
local disk=CreateClientConVar("luma_cache","1",true,false,"Allow Luma to cache UI packages on disk")
local catalog,waiting,loaded,stats={},{},{},{}
local transfer,received,helloAt,attempts=nil,false,0,0
local pump,paused
local ticket=0
local metrics={networkBytes=0,chunks=0,packages=0,retries=0,pauses=0,resumes=0,
    diskHits=0,memoryHits=0,evictions=0,failures=0,cancellations=0,corruptCache=0}
local retry,sequence={},0
local memory=CreateClientConVar("luma_memory_mib","12",true,false,"Unpacked Luma document cache in MiB",4,64)
local function remember(id,hash,doc)
    sequence=sequence+1
    loaded[id]={hash=hash,doc=doc,used=sequence}
    local total=0
    for _,v in pairs(loaded) do total=total+#v.doc end
    while total>memory:GetInt()*1048576 do
        local first
        for key,v in pairs(loaded) do
            if not first or v.used<loaded[first].used then first=key end
        end
        total=total-#loaded[first].doc
        metrics.evictions=metrics.evictions+1
        loaded[first]=nil
    end
end
local function fileName(hash) return folder..hash..".dat" end
local function validHash(s) return #s==64 and s:match("^[0-9a-f]+$") end

-- Only prune our own hash-named files. A cache miss is always recoverable.
local function prune()
    local files=file.Find(folder.."*.dat","DATA","datedesc")
    local used=0
    for _,name in ipairs(files) do
        if validHash(name:sub(1,-5)) then
            local path=folder..name
            used=used+math.max(0,file.Size(path,"DATA"))
            if used>32*1024*1024 then file.Delete(path) end
        end
    end
end
local function unpackDoc(p,bytes)
    if not bytes or #bytes~=p.size or util.SHA256(bytes)~=p.hash then return end
    local doc=util.Decompress(bytes,limits.html)
    if not doc or #doc==0 or #doc>limits.html then return end
    return doc
end
local function finish(id,doc,source)
    local p=catalog[id]
    if doc then
        remember(id,p.hash,doc)
        stats[id]=source
        if source=="network" then metrics.packages=metrics.packages+1 end
        if source=="disk" then metrics.diskHits=metrics.diskHits+1 end
    else
        metrics.failures=metrics.failures+1
        stats[id]="error"
        Luma.Print("error",id,source)
    end
    local list=waiting[id] or {}
    waiting[id],retry[id]=nil,nil
    for _,cb in ipairs(list) do
        local ok,err=pcall(cb,doc,source)
        if not ok then ErrorNoHalt("[Luma] "..tostring(err).."\n") end
    end
end
local function hello()
    helloAt=RealTime()
    attempts=attempts+1
    net.Start("luma1.hello")
    net.SendToServer()
end
hook.Add("InitPostEntity","Luma.Hello",function()
    if not received then hello() end
end)

local function cached(p)
    if not disk:GetBool() or not p.cache then return end
    local path=fileName(p.hash)
    if file.Size(path,"DATA")~=p.size then return end
    local doc=unpackDoc(p,file.Read(path,"DATA"))
    if not doc then metrics.corruptCache=metrics.corruptCache+1 end
    return doc
end
local function foreground()
    local id,first
    for key,list in pairs(waiting) do
        if #list>0 and (not first or list.ticket<first) then id,first=key,list.ticket end
    end
    return id
end
local function request(id,p)
    if paused and paused.id==id then
        transfer,paused=paused,nil
        metrics.resumes=metrics.resumes+1
    else transfer={id=id,parts={},size=0} end
    stats[id]="downloading"
    transfer.deadline=RealTime()+15
    net.Start("luma1.get")
    net.WriteString(id)
    net.WriteString(p.hash)
    net.WriteUInt(transfer.size,32)
    net.SendToServer()
end
pump=function()
    if not received or transfer then return end
    while next(waiting) and not transfer do
        local id=foreground() or (paused and paused.id) or next(waiting)
        local p=catalog[id]
        if not p then finish(id,nil,"unregistered app")
        elseif loaded[id] then finish(id,loaded[id].doc,stats[id])
        elseif paused and paused.id==id then request(id,p)
        else
            local doc=cached(p)
            if doc then finish(id,doc,"disk")
            else request(id,p) end
        end
    end
end

function Luma.Fetch(id,cb)
    assert(Luma.ValidID(id) and isfunction(cb),"expected an application ID and callback")
    if loaded[id] then
        sequence=sequence+1
        metrics.memoryHits=metrics.memoryHits+1
        loaded[id].used=sequence
        return cb(loaded[id].doc,stats[id])
    end
    if not waiting[id] and table.Count(waiting)>=limits.apps*2 then return cb(nil,"fetch queue full") end
    if waiting[id] and #waiting[id]>=128 then return cb(nil,"too many waiting views") end
    waiting[id]=waiting[id] or {}
    local list=waiting[id]
    if #list==0 then ticket=ticket+1 list.ticket=ticket end
    table.insert(list,cb)
    -- A disk hit must not wait behind an unrelated large transfer.
    if transfer and transfer.id~=id and catalog[id] and #list==1 and not (paused and paused.id==id) then
        local doc=cached(catalog[id])
        if doc then finish(id,doc,"disk") return end
    end
    pump()
    -- Detach closed windows immediately. Other consumers still share the same transfer.
    return function()
        if waiting[id]~=list then return end
        if not table.HasValue(list,cb) then return end
        metrics.cancellations=metrics.cancellations+1
        table.RemoveByValue(list,cb)
        if #list==0 and not (transfer and transfer.id==id) and not (paused and paused.id==id) and not (catalog[id] and catalog[id].preload) then
            waiting[id],retry[id]=nil,nil
        end
    end
end

net.Receive("luma1.catalog",function()
    local count=net.ReadUInt(8)
    if count>limits.apps then return end
    local incoming={}
    for i=1,count do
        local id,hash=net.ReadString(),net.ReadString()
        local size=net.ReadUInt(32)
        if not Luma.ValidID(id) or incoming[id] or not validHash(hash) or size<1 or size>limits.packed then return end
        incoming[id]={hash=hash,size=size,preload=net.ReadBool(),cache=net.ReadBool()}
    end
    local old=catalog
    catalog,received,attempts=incoming,true,0
    local changed={}
    if transfer then
        local id=transfer.id
        if not incoming[id] or incoming[id].hash~=old[id].hash then transfer=nil end
    end
    if paused and (not incoming[paused.id] or incoming[paused.id].hash~=old[paused.id].hash) then paused=nil end
    for id,p in pairs(old) do
        if not incoming[id] or incoming[id].hash~=p.hash then
            loaded[id],stats[id],retry[id]=nil,nil,nil
            changed[#changed+1]=id
        end
    end
    for _,id in ipairs(changed) do hook.Run("LumaAssetChanged",id) end
    for id,p in pairs(incoming) do
        if p.preload and not loaded[id] then waiting[id]=waiting[id] or {} end
    end
    pump()
end)

net.Receive("luma1.data",function(bits)
    local t=transfer
    if not t or bits<73*8 or bits>(limits.chunk+128)*8 then return end
    local id,hash=net.ReadString(),net.ReadString()
    local offset,n=net.ReadUInt(32),net.ReadUInt(16)
    local p=catalog[id]
    if not p or id~=t.id or hash~=p.hash or offset~=t.size then return end
    if n<1 or n>limits.chunk or offset+n>p.size or bits<(#id+#hash+8+n)*8 then return end
    local part=net.ReadData(n)
    if not part or #part~=n then return end
    t.parts[#t.parts+1]=part
    t.size=t.size+n
    t.deadline=RealTime()+15
    metrics.networkBytes=metrics.networkBytes+n
    metrics.chunks=metrics.chunks+1
    if t.size<p.size then
        -- Yield only at a validated chunk boundary. Keep at most one interrupted preload.
        local nextID=not paused and p.preload and #waiting[id]==0 and foreground()
        if nextID and catalog[nextID] then
            paused,transfer=t,nil
            stats[id]="paused"
            metrics.pauses=metrics.pauses+1
            request(nextID,catalog[nextID])
        end
        return
    end
    transfer=nil
    local bytes=table.concat(t.parts)
    local doc=unpackDoc(p,bytes)
    if doc and p.cache and disk:GetBool() then
        file.CreateDir("luma/v1")
        if file.Write(fileName(hash),bytes) then prune()
        else Luma.Print("warn",id,"disk write failed, using memory") end
    end
    finish(id,doc,doc and "network" or "invalid package")
    pump()
end)

timer.Create("Luma.Timeout",1,0,function()
    if transfer and RealTime()>transfer.deadline then
        local id=transfer.id
        transfer=nil
        received=false
        if retry[id] then finish(id,nil,"transfer timed out twice")
        else retry[id]=true metrics.retries=metrics.retries+1 end
        hello()
    elseif not received and IsValid(LocalPlayer()) and RealTime()-helloAt>5 then
        if attempts<3 then hello()
        elseif next(waiting) then
            for _,id in ipairs(table.GetKeys(waiting)) do finish(id,nil,"no server manifest") end
            attempts=0
        end
    end
end)

function Luma.HasCatalog() return received end
function Luma.AssetInfo(id)
    local p=catalog[id]
    local t=transfer and transfer.id==id and transfer or paused and paused.id==id and paused
    if p then return {hash=p.hash,bytes=p.size,resident=loaded[id]~=nil,progress=t and t.size or nil,
        source=stats[id] or "lazy",cache=p.cache and disk:GetBool()} end
end
function Luma.Delivery()
    local out=table.Copy(metrics)
    out.residentBytes,out.documents=0,0
    for _,v in pairs(loaded) do
        out.residentBytes=out.residentBytes+#v.doc
        out.documents=out.documents+1
    end
    out.waiting=table.Count(waiting)
    out.active=transfer and transfer.id
    out.paused=paused and paused.id
    out.buffered=(transfer and transfer.size or 0)+(paused and paused.size or 0)
    return out
end
concommand.Add("luma_stats",function()
    for id in SortedPairs(catalog) do
        local info=Luma.AssetInfo(id)
        Luma.Print("info",("%-24s"):format(id),("%7d bytes  %-12s %s"):format(info.bytes,info.source,info.hash:sub(1,12)))
    end
end)

function Luma.Assets()
    local assets={}
    for id in pairs(catalog) do assets[id]=Luma.AssetInfo(id) end
    return assets
end
concommand.Add("luma_cache_clear",function()
    loaded,stats={},{}
    local files=file.Find(folder.."*.dat","DATA")
    for _,name in ipairs(files) do
        if validHash(name:sub(1,-5)) then file.Delete(folder..name) end
    end
    Luma.Print("good","Document cache cleared. Open windows stay mounted.")
end)
