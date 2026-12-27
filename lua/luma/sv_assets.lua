local limits = Luma.Limits
local registry = {}
local clients,libraries = {},{}
local budget=CreateConVar("luma_budget_kib","128",FCVAR_ARCHIVE,
    "Total package payload KiB per 100 ms, shared round-robin",16,1024)
local watch=CreateConVar("luma_watch","0",FCVAR_NONE,"Watch web files for changes during development",0,1)
local function config(cfg)
    assert(istable(cfg) and isstring(cfg.root) and cfg.root:match("^web/[a-z0-9_./%-]+$")
        and not cfg.root:find("..",1,true) and not cfg.root:find("//",1,true),"expected a web/ directory")
    for _,key in ipairs({"scripts","styles","requires","assets","icons"}) do
        local list=cfg[key] or {}
        assert(istable(list) and #list<=64 and table.IsSequential(list),"expected an ordered "..key.." list")
        for _,item in ipairs(list) do assert(isstring(item),"expected a string in "..key) end
    end
    return table.Copy(cfg)
end
function Luma.Library(id,cfg)
    assert(Luma.ValidID(id) and id~="jquery","invalid or reserved library ID")
    local lib=config(cfg)
    assert(not libraries[id] or libraries[id].root==lib.root,"duplicate library ID")
    assert(libraries[id] or table.Count(libraries)<128,"too many libraries")
    libraries[id]=lib
end
local function resolve(cfg)
    local order,seen,visiting={},{},{}
    local jquery=cfg.jquery==true
    local function visit(id)
        if seen[id] then return end
        if id=="jquery" then jquery=true return end
        local lib=libraries[id]
        assert(lib,"missing library "..id)
        assert(not visiting[id],"circular dependency at "..id)
        visiting[id]=true
        for _,dep in ipairs(lib.requires or {}) do visit(dep) end
        visiting[id],seen[id]=nil,true
        order[#order+1]=lib
    end
    for _,id in ipairs(cfg.requires or {}) do visit(id) end
    order[#order+1]=cfg
    return order,jquery
end
-- In developer mode a draft saved in data/ replaces its mounted file, unless the
-- mounted file is newer. See sv_dev.lua.
local function draft(path)
    return Luma.IsDev() and Luma.Draft and Luma.Draft(path) or nil
end
local function stamp(path)
    local overlay=draft(path)
    if overlay then return "draft/"..file.Time(overlay,"DATA").."/"..file.Size(overlay,"DATA") end
    return file.Time(path,"GAME").."/"..file.Size(path,"GAME")
end
local chunkKiB=CreateConVar("luma_chunk_kib","16",FCVAR_ARCHIVE,
    "KiB sent to each downloading client every 100 ms",1,16)
for _,name in ipairs({"luma1.hello","luma1.catalog","luma1.get","luma1.data"}) do
    util.AddNetworkString(name)
end

-- Only server-authored paths are read. Clients may request registered IDs only.
local function asset(path,ext,files)
    assert(path:match("^[%w_./%-]+$") and path:sub(1,1)~="/" and
        not path:find("..",1,true) and path:sub(-#ext)==ext, "invalid asset path "..path)
    local text=Luma.IsDev() and Luma.DraftTrial and Luma.DraftTrial(path)
    if text then files[path]="trial" return text end
    local overlay=draft(path)
    local name,mount=overlay or path,overlay and "DATA" or "GAME"
    assert(file.Size(name,mount)<=limits.html,"asset too large "..path)
    files[path]=stamp(path)
    local src=file.Read(name,mount)
    assert(src and #src>0, "missing or empty "..path)
    return (src:gsub("^\239\187\191",""))
end

local mime={png="image/png",jpg="image/jpeg",jpeg="image/jpeg",gif="image/gif",webp="image/webp",
    svg="image/svg+xml",woff="font/woff",woff2="font/woff2",ttf="font/ttf"}
-- Listed files become data URLs. Sources refer to them as asset:name or icon:name.
local function embed(part,files)
    local urls,loaded={},0
    local function add(key,path,ext)
        assert(file.Size(path,"GAME")<=1024*1024,"asset over 1 MiB "..path)
        files[path]=stamp(path)
        local src=file.Read(path,"GAME")
        assert(src and #src>0,"missing or empty "..path)
        loaded=loaded+#src
        assert(loaded<=limits.html,"embedded assets exceed 4 MiB")
        urls[key]="data:"..mime[ext]..";base64,"..util.Base64Encode(src,true)
    end
    for _,name in ipairs(part.assets or {}) do
        local ext=name:match("%.(%w+)$")
        assert(name:match("^[a-z0-9_][a-z0-9_./%-]*$") and not name:find("..",1,true) and mime[ext],
            "expected an image or font file: "..name)
        add("asset:"..name,part.root.."/"..name,ext)
    end
    for _,name in ipairs(part.icons or {}) do
        assert(name:match("^[a-z0-9_]+$"),"invalid icon name "..name)
        add("icon:"..name,"materials/icon16/"..name..".png","png")
    end
    if not next(urls) then return end
    -- Count first. A repeated reference to a large file must not build a huge string.
    return function(src)
        local size=#src
        local function count(key) if urls[key] then size=size+#urls[key] end end
        for key in src:gmatch("asset:[a-z0-9_./%-]+") do count(key) end
        for key in src:gmatch("icon:[a-z0-9_]+") do count(key) end
        assert(size<=limits.html,"embedded assets exceed 4 MiB. Refer to a large file once, from CSS")
        src=src:gsub("asset:[a-z0-9_./%-]+",urls)
        return (src:gsub("icon:[a-z0-9_]+",urls))
    end
end
local function lines(src) return select(2,src:gsub("\n","\n")) end

local function build(cfg,dev)
    local files,total={},0
    local order,jquery=resolve(cfg)
    dev=dev and cfg.root~="web/luma"
    local map={}
    local function read(root,name,ext)
        assert(isstring(name) and name:match("^[a-z0-9_]"),"invalid file name")
        local src=asset(root.."/"..name,ext,files)
        total=total+#src
        assert(total<=limits.html,"combined assets exceed 4 MiB")
        assert(not src:find("<!--luma:",1,true),"reserved Luma marker")
        if dev then src=src:gsub("\r\n?","\n") end
        return src
    end
    local expand=embed(cfg,files)
    local entry=read(cfg.root,cfg.entry or "index.html",".html")
    if expand then entry=expand(entry) end
    local head={'<meta charset="utf-8">',
        [[<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; font-src data:; base-uri 'none'; form-action 'none'">]]}
    local scripts={}
    local function script(src,path)
        assert(not src:lower():find("</script",1,true),"escape literal closing script tags in "..path)
        if dev then
            for _,item in ipairs(map) do assert(item[1]~=path,"script listed twice: "..path) end
            -- The browser reports this name in errors. The map gives the first line.
            map[#map+1]={path,src}
            src=src.."\n//# sourceURL="..path
        end
        scripts[#scripts+1]="<script>\n"..src.."\n</script>"
    end
    if dev then
        -- Runs before anything else, so it also sees errors while the page loads.
        head[#head+1]="<script>window.__lumaMap=<!--luma:map--></script>"
        head[#head+1]="<script data-luma-dev>\n"..read("web/luma","dev.js",".js").."\n</script>"
    end
    if jquery then scripts[#scripts+1]="<!--luma:jquery-->" end
    script(read("web/luma","runtime.js",".js"),"web/luma/runtime.js")
    local embedded=0
    local function spend(before,after)
        embedded=embedded+#after-#before
        assert(embedded<=limits.html,"embedded assets exceed 4 MiB")
        return after
    end
    for _,part in ipairs(order) do
        local replace=part==cfg and expand or embed(part,files)
        for _,path in ipairs(part.styles or {}) do
            local css=read(part.root,path,".css")
            if replace then css=spend(css,replace(css)) end
            assert(not css:lower():find("</style",1,true),"invalid stylesheet")
            head[#head+1]=(dev and '<style data-luma-file="'..part.root.."/"..path..'">\n' or "<style>\n")..css.."\n</style>"
        end
        for _,path in ipairs(part.scripts or {}) do
            local js=read(part.root,path,".js")
            script(replace and spend(js,replace(js)) or js,part.root.."/"..path)
        end
    end

    -- Accept a body fragment or a full document. No remote page is needed.
    if not entry:lower():find("<html[%s>]") then
        entry="<!doctype html><html><head></head><body>"..entry.."</body></html>"
    end
    local _,afterHead=entry:lower():find("<head%s*[^>]*>")
    local beforeEnd=entry:lower():find("</body%s*>")
    assert(afterHead and beforeEnd and afterHead<beforeEnd,"entry needs a head and body")
    local doc=entry:sub(1,afterHead)..table.concat(head)..entry:sub(afterHead+1,beforeEnd-1)
        ..table.concat(scripts)..entry:sub(beforeEnd)
    if dev then
        -- Document line on which each file starts.
        local at,line,found=1,1,{}
        for _,item in ipairs(map) do
            local first=doc:find("<script>\n"..item[2].."\n//# sourceURL="..item[1],at,true)
            line=line+lines(doc:sub(at,first-1))
            found[item[1]]=line+1
            at=first
        end
        doc=doc:gsub("<!%-%-luma:map%-%->",function()
            return util.TableToJSON({files=found,entry=cfg.root.."/"..(cfg.entry or "index.html"),shift=lines(table.concat(head))})
        end,1)
    end
    assert(#doc<=limits.html,"document exceeds 4 MiB")
    local bytes=util.Compress(doc)
    assert(bytes and #bytes<=limits.packed,"package exceeds 1 MiB compressed")
    if #bytes>256*1024 and not dev then Luma.Print("warn",cfg.root,"large package, "..math.Round(#bytes/1024).." KiB") end
    return {cfg=cfg,files=files,bytes=bytes,hash=util.SHA256(bytes),raw=#doc,dev=dev or nil}
end

local function catalog(ply)
    net.Start("luma1.catalog")
    net.WriteUInt(table.Count(registry),8)
    for id,p in pairs(registry) do
        net.WriteString(id)
        net.WriteString(p.hash)
        net.WriteUInt(#p.bytes,32)
        net.WriteBool(p.cfg.preload==true)
        net.WriteBool(p.cfg.cache~=false)
    end
    net.Send(ply)
end

local function notify()
    timer.Create("Luma.Catalog",0.1,1,function()
        for ply,c in pairs(clients) do
            if IsValid(ply) then
                local job=c.job
                if job and (not registry[job.id] or registry[job.id].hash~=job.pack.hash) then c.job=nil end
                catalog(ply)
            end
        end
    end)
end

function Luma.Register(id,cfg)
    if id=="luma_desktop" then assert(not registry[id] and cfg.root=="web/luma","reserved desktop package") end
    assert(Luma.ValidID(id),"invalid application ID")
    assert(istable(cfg) and isstring(cfg.root),"expected a root directory")
    assert(id~="luma_editor" or cfg.root=="web/luma/editor","reserved editor package")
    assert(not registry[id] or registry[id].cfg.root==cfg.root,"duplicate application ID: "..id)
    assert(registry[id] or table.Count(registry)<limits.apps,"too many applications")
    local prev=registry[id]
    local p=build(config(cfg),Luma.IsDev() and id~="luma_editor")
    registry[id]=p
    if not prev or prev.hash~=p.hash or prev.cfg.preload~=cfg.preload or prev.cfg.cache~=cfg.cache then
        notify()
    end
    Luma.Print("info",id,("%.1f KiB, %.1f KiB to download"):format(p.raw/1024,#p.bytes/1024))
    return p.hash
end

function Luma.Unregister(id)
    assert(id~="luma_desktop","reserved desktop package")
    if not registry[id] then return false end
    registry[id]=nil
    notify()
    return true
end

net.Receive("luma1.hello",function(bits,ply)
    if bits>8 then return end
    local c=clients[ply] or {}
    if (c.hello or 0)>RealTime() then return end
    clients[ply]=c
    c.hello=RealTime()+1
    c.job=nil
    catalog(ply)
end)
net.Receive("luma1.get",function(bits,ply)
    local c=clients[ply]
    if bits<67*8 or bits>118*8 or not c then return end
    -- Bound parsing work as well as outbound bandwidth. Normal traffic is at most
    -- one request per received slice, with room for catalog changes and retries.
    local now=RealTime()
    c.tokens=math.min(32,(c.tokens or 32)+math.max(0,now-(c.lastGet or now))*24)
    c.lastGet=now
    if c.tokens<1 then return end
    c.tokens=c.tokens-1
    -- A foreground package can replace a preload after it made progress.
    -- Keep the same aggregate scheduler and never keep two jobs for one player.
    if c.job and (c.job.offset==0 or not c.job.pack.cfg.preload) then return end
    local id,hash=net.ReadString(),net.ReadString()
    local p=registry[id]
    if not p or p.hash~=hash then return end
    if c.job and c.job.id==id then return end
    local offset=0
    local header=(#id+#hash+2)*8
    if bits==header+32 then offset=net.ReadUInt(32)
    elseif bits~=header then return end
    if offset>=#p.bytes then return end
    c.job={id=id,pack=p,offset=offset}
end)
hook.Add("PlayerDisconnected","Luma.Cleanup",function(ply) clients[ply]=nil end)

-- Each client has one transfer and gets at most one slice per tick.
local cursor=0
timer.Create("Luma.Stream",0.10,0,function()
    local active={}
    for ply,c in pairs(clients) do
        if not IsValid(ply) then clients[ply]=nil
        elseif c.job then active[#active+1]=ply end
    end
    if #active==0 then return end
    table.sort(active,function(a,b) return a:EntIndex()<b:EntIndex() end)
    local first=1
    for i,ply in ipairs(active) do
        if ply:EntIndex()>cursor then first=i break end
    end
    local remaining=budget:GetInt()*1024
    for i=0,#active-1 do
        if remaining<1024 then break end
        local ply=active[1+(first+i-1)%#active]
        local c=clients[ply]
        local job=c.job
        local p=registry[job.id]
        cursor=ply:EntIndex()
        if not p or p.hash~=job.pack.hash then c.job=nil
        else
            local size=math.min(chunkKiB:GetInt()*1024,limits.chunk,remaining)
            local bytes=p.bytes:sub(job.offset+1,job.offset+size)
            net.Start("luma1.data")
            net.WriteString(job.id)
            net.WriteString(p.hash)
            net.WriteUInt(job.offset,32)
            net.WriteUInt(#bytes,16)
            net.WriteData(bytes,#bytes)
            net.Send(ply)
            job.offset=job.offset+#bytes
            remaining=remaining-#bytes
            if job.offset==#p.bytes then c.job=nil end
        end
    end
end)

local failed={}
local function refresh(only)
    local changed=false
    for id,p in pairs(registry) do
        if not only or only==id then
            local ok,candidate=pcall(build,p.cfg,Luma.IsDev() and id~="luma_editor")
            if not ok then
                if failed[id]~=candidate then Luma.Print("error",id,p.dev and not Luma.IsDev() and "not served" or "last working version kept",(tostring(candidate):gsub("^.-%.lua:%d+: ",""))) end
                failed[id]=candidate
                -- Never serve a developer build, which may hold drafts, once the mode is off.
                if p.dev and not Luma.IsDev() then registry[id],changed=nil,true end
            else
                failed[id]=nil
                registry[id]=candidate
                if p.hash~=candidate.hash then
                    changed=true
                    Luma.Print("good",id,"updated")
                end
            end
        end
    end
    if changed then notify() end
    if only then return failed[only]==nil,failed[only] end
end
-- Server only. Used by the developer tools.
Luma.Build={check=function(id) return pcall(build,registry[id].cfg,true) end,refresh=refresh,registry=registry}
concommand.Add("luma_refresh",function(ply,_,args)
    if not IsValid(ply) then refresh(args[1]) end
end)
concommand.Add("luma_packages",function(ply)
    if IsValid(ply) then return end
    for id,p in SortedPairs(registry) do
        Luma.Print("info",("%-24s"):format(id),("%2d files  %7d raw  %6d packed  %s"):format(table.Count(p.files),p.raw,#p.bytes,p.hash:sub(1,12)))
    end
end)
timer.Create("Luma.Watch",1,0,function()
    if not watch:GetBool() and not Luma.IsDev() then return end
    for id,p in pairs(registry) do
        for path,old in pairs(p.files) do
            if stamp(path)~=old then refresh(id) break end
        end
    end
end)
