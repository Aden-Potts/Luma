-- Developer mode: drafts, scaffolding and the editor's server half.
-- Every request is refused unless luma_dev is 1 on the server and the player is a superadmin.
local base="luma/dev/"
local maxFile=256*1024
local reg=Luma.Build.registry
local drafts={}
util.AddNetworkString("luma1.dev")
util.AddNetworkString("luma1.devmode")

local function overlay(path) return base..path..".txt" end
local warned={}
-- Text being checked by a save, before it is written.
local trial
function Luma.DraftTrial(path) return trial and trial.path==path and trial.text or nil end
-- Returns the data/ path of the draft that replaces a mounted file. The newest copy wins,
-- so saving a file on disk is never hidden by an older draft.
function Luma.Draft(path)
    local name=overlay(path)
    if not file.Exists(name,"DATA") then return end
    if file.Exists(path,"GAME") and file.Time(path,"GAME")>file.Time(name,"DATA") then
        if not warned[path] then
            warned[path]=true
            Luma.Print("warn",path,"newer on disk than its draft, using the file on disk")
        end
        return
    end
    warned[path]=nil
    return name
end

local function validFile(name)
    return isstring(name) and #name<=64 and name:match("^[a-z0-9_][a-z0-9_./%-]*$") and
        not name:find("..",1,true) and not name:find("//",1,true) and
        (name:match("%.html$") or name:match("%.css$") or name:match("%.js$") or name=="preview.json")
end
local function editable(id)
    local p=isstring(id) and reg[id]
    return p and id~="luma_desktop" and id~="luma_editor" and p or nil
end
local function filesOf(p)
    local list={p.cfg.entry or "index.html"}
    for _,name in ipairs(p.cfg.styles or {}) do list[#list+1]=name end
    for _,name in ipairs(p.cfg.scripts or {}) do list[#list+1]=name end
    list[#list+1]="preview.json"
    return list
end
local function owns(p,name)
    return validFile(name) and table.HasValue(filesOf(p),name)
end
local function current(path)
    local name=Luma.Draft(path)
    local src=name and file.Read(name,"DATA") or file.Read(path,"GAME")
    return src and (src:gsub("^\239\187\191",""):gsub("\r\n?","\n"))
end
-- No draft is replaced or removed until its previous text is safely in a .bak file.
local function backup(path,text)
    local name=base..path..".bak.txt"
    file.Write(name,text)
    return file.Read(name,"DATA")==text
end
-- Puts an active draft back. An inactive one stays in its backup, because writing it
-- again would make it newer than the file on disk.
local function restore(path,text)
    local name=overlay(path)
    if not text then
        file.Delete(name)
        if file.Exists(name,"DATA") then error("could not remove data/"..name..". Delete it by hand",0) end
        return
    end
    file.Write(name,text)
    if file.Read(name,"DATA")~=text then
        file.Delete(name)
        error("the disk is failing. The previous draft is in data/"..base..path..".bak.txt",0)
    end
end
local function write(path,text)
    local name=overlay(path)
    file.CreateDir(string.GetPathFromFilename(name))
    local old=file.Read(name,"DATA")
    if old and not backup(path,old) then return false end
    local active=Luma.Draft(path)~=nil
    file.Write(name,text)
    if file.Read(name,"DATA")==text then return true end
    restore(path,active and old or nil)
    return false
end
local function projectFile(id) return base.."projects/"..id..".json" end
local function saveProject(id,cfg)
    file.CreateDir(base.."projects")
    local json=util.TableToJSON({styles=cfg.styles,scripts=cfg.scripts,requires=cfg.requires},true)
    local name=projectFile(id)
    local old=file.Read(name,"DATA")
    if old then
        -- Never touch the only copy of a manifest without a verified backup.
        local backup=base.."projects/"..id..".bak.txt"
        file.Write(backup,old)
        if file.Read(backup,"DATA")~=old then return false end
    end
    file.Write(name,json)
    if file.Read(name,"DATA")==json then return true end
    if old then file.Write(name,old) else file.Delete(name) end
    return false
end
local function loadProject(id)
    if reg[id] then return end
    local data=util.JSONToTable(file.Read(projectFile(id),"DATA") or "")
    if not istable(data) then return end
    local ok,err=pcall(Luma.Register,id,{root="web/"..id,entry="index.html",
        styles=data.styles,scripts=data.scripts,requires=data.requires})
    if ok then drafts[id]=true else Luma.Print("error",id,"draft",(tostring(err):gsub("^.-%.lua:%d+: ",""))) end
end

Luma.Templates={"counter","menu","hud"}
-- Creates a draft project. Lua cannot write into addons/, so tools/luma.ps1 exports it later.
function Luma.NewProject(id,template)
    template=template~=nil and template~="" and template or "counter"
    if not Luma.IsDev() then return false,"set luma_dev 1 on the server first" end
    if not Luma.ValidID(id) or not id:match("^[a-z][a-z0-9_]*$") then
        return false,"use a short name with lowercase letters, digits and underscores"
    end
    if id:sub(1,5)=="luma_" then return false,"names starting with luma_ are reserved" end
    if not table.HasValue(Luma.Templates,template) then
        return false,"unknown template. Use "..table.concat(Luma.Templates,", ")
    end
    if reg[id] or file.Exists(projectFile(id),"DATA") or file.Exists("web/"..id,"GAME") then
        return false,id.." already exists"
    end
    for _,name in ipairs({"index.html","style.css","app.js","preview.json"}) do
        local src=file.Read("web/luma/templates/"..template.."/"..name,"GAME")
        if not src then return false,"template file missing: "..name end
        src=src:gsub("\r\n?","\n"):gsub("{{id}}",id)
        if not write("web/"..id.."/"..name,src) then return false,"could not write to data/" end
    end
    if not saveProject(id,{styles={"style.css"},scripts={"app.js"},requires={"luma.ui"}}) then
        return false,"could not write to data/"
    end
    loadProject(id)
    if not reg[id] then return false,"the new project did not build. See the server console" end
    return true
end
-- The Lua a developer copies into an addon.
local function luaFor(id,cfg)
    local src=file.Read("web/luma/templates/client.lua.txt","GAME") or ""
    local function list(t) return "{"..table.concat(t and #t>0 and (function() local o={} for i,v in ipairs(t) do o[i]=string.format("%q",v) end return o end)() or {},", ").."}" end
    local preview=util.JSONToTable(current(cfg.root.."/preview.json") or "") or {}
    local handlers={}
    for _,name in ipairs(cfg.scripts or {}) do
        for event in (current(cfg.root.."/"..name) or ""):gmatch("Luma%.emit%(%s*[\"']([%w_:.%-]+)[\"']") do handlers[event]=true end
    end
    local html=current(cfg.root.."/"..(cfg.entry or "index.html")) or ""
    for _,kind in ipairs({"click","change","submit"}) do
        for event in html:gmatch('data%-luma%-'..kind..'="([%w_:.%-]+)"') do handlers[event]=true end
    end
    local on={}
    for event in SortedPairs(handlers) do
        on[#on+1]=('app:On("%s", function(data)\n        -- Update your data here, then: app:Patch({key=value})\n    end)'):format(event)
    end
    local function literal(v,depth)
        if isstring(v) then return (string.format("%q",v):gsub("\\\n","\\n")) end
        if not istable(v) then return tostring(v) end
        if depth>20 then return "{}" end
        local out={}
        if #v>0 then for i,x in ipairs(v) do out[i]=literal(x,depth+1) end
        else for k,x in SortedPairs(v) do out[#out+1]="["..string.format("%q",tostring(k)):gsub("\\\n","\\n").."]="..literal(x,depth+1) end end
        return "{"..table.concat(out,", ").."}"
    end
    local function pixels(v,default) return isnumber(v) and v==v and math.Clamp(math.floor(v),20,8192) or default end
    local values={id=id,styles=list(cfg.styles),scripts=list(cfg.scripts),requires=list(cfg.requires),
        width=tostring(pixels(preview.width,400)),height=tostring(pixels(preview.height,300)),
        hud=preview.hud and "hud=true" or "draggable=true",state=literal(preview.state or {},0),handlers=#on>0 and table.concat(on,"\n    ") or "-- This page sends no events yet."}
    return (src:gsub("{{(%w+)}}",values))
end

-- Tells the other superadmins in chat.
local function others(except,text,kind)
    local list={}
    for _,p in ipairs(player.GetHumans()) do if p~=except and p:IsSuperAdmin() then list[#list+1]=p end end
    if #list>0 then Luma.Chat(list,kind or "info",text) end
end
local ops={}
Luma.DevOps=ops
function ops.list()
    local list={}
    for id,p in SortedPairs(reg) do
        if editable(id) then
            local files={}
            for i,name in ipairs(filesOf(p)) do
                files[i]={name=name,draft=Luma.Draft(p.cfg.root.."/"..name)~=nil}
            end
            list[#list+1]={id=id,root=p.cfg.root,draft=drafts[id]==true,files=files}
        end
    end
    return {projects=list,templates=Luma.Templates}
end
function ops.read(q)
    local p=assert(editable(q.project),"unknown project")
    if q.file=="lua" then return {text=luaFor(q.project,p.cfg),readonly=true} end
    assert(owns(p,q.file),"file is not part of this project")
    local text=current(p.cfg.root.."/"..q.file) or (q.file=="preview.json" and '{\n  "width": 400,\n  "height": 300,\n  "state": {}\n}\n')
    assert(text,"file is missing")
    assert(#text<=maxFile,"file is over 256 KiB. Edit it on disk")
    return {text=text,hash=util.SHA256(text),draft=Luma.Draft(p.cfg.root.."/"..q.file)~=nil}
end
function ops.save(q,ply)
    local p=assert(editable(q.project),"unknown project")
    assert(owns(p,q.file),"file is not part of this project")
    assert(isstring(q.text) and #q.text>0 and #q.text<=maxFile and not q.text:find("\0",1,true),"the file must have 1 byte to 256 KiB of text")
    local path=p.cfg.root.."/"..q.file
    local before,wasDraft=current(path),Luma.Draft(path)~=nil
    -- The editor asks first, then sends this hash back, so it only replaces the version it was told about.
    if before and q.base~=util.SHA256(before) then return {conflict=util.SHA256(before)} end
    if q.file=="preview.json" then assert(istable(util.JSONToTable(q.text)),"preview.json is not valid JSON") end
    -- Try the text first. A draft that does not build never reaches the disk.
    trial={path=path,text=q.text}
    local ran,ok,err=pcall(Luma.Build.check,q.project)
    trial=nil
    if not ran or not ok then error((tostring(ran and err or ok):gsub("^.-:%d+: ","")),0) end
    local old=file.Read(overlay(path),"DATA")
    assert(write(path,q.text),"could not write the draft to data/")
    ok,err=Luma.Build.refresh(q.project)
    if not ok then
        -- Something else changed since the check. Go back to what was being served.
        restore(path,wasDraft and old or nil)
        Luma.Build.refresh(q.project)
        error((tostring(err):gsub("^.-:%d+: ","")),0)
    end
    Luma.Print("good",path,"saved by "..ply:Nick())
    others(ply,ply:Nick().." saved "..path)
    return {hash=util.SHA256(q.text)}
end
-- Drops the draft and returns to the mounted file. A project that only exists as a draft keeps its files.
function ops.revert(q)
    local p=assert(editable(q.project),"unknown project")
    assert(owns(p,q.file),"file is not part of this project")
    local path=p.cfg.root.."/"..q.file
    assert(file.Exists(path,"GAME"),"there is no file on disk to go back to")
    assert(q.base==util.SHA256(current(path) or ""),"changed since you opened it")
    local old=file.Read(overlay(path),"DATA")
    if old then
        assert(backup(path,old),"could not keep a backup, so nothing was reverted")
        local active=Luma.Draft(path)~=nil
        file.Delete(overlay(path))
        assert(not file.Exists(overlay(path),"DATA"),"could not remove the draft")
        local ok,err=Luma.Build.refresh(q.project)
        if not ok then
            restore(path,active and old or nil)
            Luma.Build.refresh(q.project)
            error("the file on disk does not build, so the draft was kept: "..(tostring(err):gsub("^.-:%d+: ","")),0)
        end
    end
    return ops.read(q)
end
function ops.create(q)
    local ok,err=Luma.NewProject(q.project,q.template)
    assert(ok,err)
    return ops.list()
end
function ops.add(q)
    local p=assert(editable(q.project),"unknown project")
    assert(drafts[q.project],"list new files in this addon's Luma.Register call")
    local ext=isstring(q.file) and validFile(q.file) and q.file:match("%.(%w+)$")
    assert(ext=="css" or ext=="js","use a lowercase name ending in .css or .js")
    assert(not owns(p,q.file) and #filesOf(p)<32,"that file already exists, or the project has too many files")
    local cfg=table.Copy(p.cfg)
    local key=ext=="css" and "styles" or "scripts"
    cfg[key]=cfg[key] or {}
    table.insert(cfg[key],q.file)
    local path=cfg.root.."/"..q.file
    assert(not file.Exists(overlay(path),"DATA"),"a draft with that name already exists in data/")
    assert(write(path,ext=="css" and "/* "..q.file.." */\n" or "// "..q.file.."\n"),"could not write to data/")
    local ok,err=pcall(Luma.Register,q.project,cfg)
    if not ok or not saveProject(q.project,cfg) then
        file.Delete(overlay(path))
        if ok then Luma.Register(q.project,p.cfg) end
        error(ok and "could not write the project file" or (tostring(err):gsub("^.-:%d+: ","")),0)
    end
    return ops.list()
end

-- One bounded, compressed request per message. Unauthorized messages are dropped unread.
local function allowed(ply) return Luma.IsDev() and IsValid(ply) and ply:IsSuperAdmin() end
local buckets=setmetatable({},{__mode="k"})
local function reply(ply,data)
    if not allowed(ply) then return end
    local bytes=util.Compress(util.TableToJSON(data))
    if #bytes>60000 then bytes=util.Compress(util.TableToJSON({id=data.id,error="the reply is too large for the editor"})) end
    net.Start("luma1.dev")
    net.WriteData(bytes,#bytes)
    net.Send(ply)
end
net.Receive("luma1.dev",function(bits,ply)
    if not allowed(ply) or bits%8~=0 or bits<8 or bits>61000*8 then return end
    local b=buckets[ply] or {tokens=20,at=RealTime()}
    buckets[ply]=b
    b.tokens,b.at=math.min(20,b.tokens+(RealTime()-b.at)*8),RealTime()
    if b.tokens<1 then return end
    b.tokens=b.tokens-1
    local json=util.Decompress(net.ReadData(bits/8),maxFile*2+4096)
    local q=json and util.JSONToTable(json,false,true)
    if not istable(q) or not isnumber(q.id) or not isstring(q.op) then return end
    local fn=rawget(ops,q.op)
    if not isfunction(fn) then return reply(ply,{id=q.id,error="unknown request"}) end
    local ok,result=pcall(fn,q,ply)
    if ok then reply(ply,{id=q.id,data=result or {}})
    else reply(ply,{id=q.id,error=(tostring(result):gsub("^.-%.lua:%d+: ",""))}) end
end)

local function apply()
    if Luma.IsDev() then
        Luma.Register("luma_editor",{root="web/luma/editor",entry="index.html",styles={"editor.css"},
            scripts={"highlight.js","editor.js"}})
        Luma.Build.refresh()
        for _,name in ipairs((file.Find(base.."projects/*.json","DATA"))) do
            local id=name:sub(1,-6)
            if Luma.ValidID(id) then loadProject(id) end
        end
    else
        for id in pairs(drafts) do Luma.Unregister(id) end
        drafts={}
        Luma.Unregister("luma_editor")
        Luma.Build.refresh()
    end
end
-- Wait until every addon has registered, so an installed addon wins over a draft with its name.
hook.Add("InitPostEntity","Luma.Dev",function() if Luma.IsDev() then apply() end end)
cvars.AddChangeCallback("luma_dev",function(_,old,new)
    if tobool(old)==tobool(new) then return end
    apply()
    net.Start("luma1.devmode")
    net.Broadcast()
    local on=Luma.IsDev()
    local text=on and "Developer mode is on. Drafts and page errors are live for everyone here." or "Developer mode is off. Drafts are ignored."
    Luma.Print(on and "warn" or "good",text)
    others(nil,text,on and "warn" or "good")
end,"Luma.Dev")
concommand.Add("luma_new",function(ply,_,args)
    if IsValid(ply) then return end
    local ok,err=Luma.NewProject(args[1] or "",args[2])
    if ok then Luma.Print("good",args[1],"created. Edit it in game with: luma_edit "..args[1])
    else Luma.Print("error",err) end
end,function(cmd,text)
    local out={}
    for _,name in ipairs(Luma.Templates) do out[#out+1]=cmd.." my_app "..name end
    return out
end,"Create a Luma project: luma_new <name> [counter|menu|hud]")
