-- Developer mode on the client: problems, live updates and previews.
-- Nothing here runs unless the server has luma_dev 1.
local problems={}
local function text(v,max) return isstring(v) and v:sub(1,max) or nil end
local function add(app,kind,message,file,line)
    local last
    for _,p in ipairs(problems) do
        if p.app==app.id and p.message==message and p.file==file and p.line==line then last=p break end
    end
    if last then
        last.count,last.time=last.count+1,os.time()
        hook.Run("LumaProblem",last)
        return last
    end
    if #problems>=100 then table.remove(problems,1) end
    local p={app=app.id,kind=kind,message=message,file=file,line=line,count=1,time=os.time()}
    problems[#problems+1]=p
    if file then Luma.Print(kind=="warning" and "warn" or "error",app.id,file..(line and ":"..line or ""),message)
    else Luma.Print(kind=="warning" and "warn" or "error",app.id,message) end
    hook.Run("LumaProblem",p)
    return p
end
function Luma.Problems() return table.Copy(problems) end
function Luma.ClearProblems(id)
    for i=#problems,1,-1 do if not id or problems[i].app==id then table.remove(problems,i) end end
    hook.Run("LumaProblem")
end
-- Reports come from page code, so treat every field as untrusted text.
hook.Add("LumaPageError","Luma.Dev",function(app,data)
    if not istable(data) then return end
    app.devReports=(app.devReports or 0)+1
    if app.devReports>200 then return end
    local kind=data.kind=="warning" and "warning" or "error"
    local file=text(data.file,120)
    if file and not file:match("^web/[a-z0-9_./%-]+$") then file=nil end
    local line=isnumber(data.line) and data.line>0 and data.line<1e7 and math.floor(data.line) or nil
    add(app,kind,text(data.message,1000) or "unknown error",file,line)
end)
hook.Add("LumaHandlerError","Luma.Dev",function(app,name,why)
    local file,line,message=why:match("^(%S-%.lua):(%d+): (.*)$")
    message=("app:On(\"%s\") failed: %s"):format(name,message or why)
    add(app,"error",message,file,tonumber(line))
    app:Dev("problem",{file=file,line=tonumber(line),message=message:sub(1,1000)})
end)
hook.Add("LumaUnhandled","Luma.Dev",function(app,name,data)
    if app.preview then hook.Run("LumaPreviewEvent",app,name,data) return end
    local message=("the page sent \"%s\" but there is no app:On(\"%s\")"):format(name,name)
    if not app.unhandled then app.unhandled={} end
    if app.unhandled[name] or table.Count(app.unhandled)>=50 then return end
    app.unhandled[name]=true
    add(app,"warning",message)
end)
hook.Add("LumaError","Luma.Dev",function(app,why) if Luma.IsDev() then add(app,"error",why) end end)

-- Splits a developer build into its stylesheets and everything else.
local function split(doc)
    local styles,order={},{}
    local rest=doc:gsub('<style data%-luma%-file="([^"]+)">\n(.-)\n</style>',function(name,css)
        styles[name]=css
        order[#order+1]=name
        return "<style "..name..">"
    end)
    rest=rest:gsub("window%.__lumaMap=[^\n]*","",1)
    return styles,rest
end
local function restyle(app,doc)
    if not app.doc or not app.ready or app.preparing or not app:IsOpen() then return false end
    local old,before=split(app.doc)
    local new,after=split(doc)
    if before~=after then return false end
    local changed={}
    for name,css in pairs(new) do
        if old[name]~=css then
            if #css>48000 then return false end
            changed[#changed+1]={file=name,css=css}
        end
    end
    for _,item in ipairs(changed) do if not app:Dev("style",item) then return false end end
    app.doc=doc
    return true
end
local swaps={}
function Luma.HotSwap(id)
    if swaps[id] then swaps[id]() swaps[id]=nil end
    local gens=setmetatable({},{__mode="k"})
    for _,app in ipairs(Luma.Windows()) do if app.id==id then gens[app]=app.generation end end
    if not next(gens) then return end
    local function reload(app)
        app.unhandled,app.devReports=nil,nil
        app:Reload()
    end
    local finished
    local cancel=Luma.Fetch(id,function(doc)
        finished,swaps[id]=true,nil
        for app,gen in pairs(gens) do
            -- A window that changed in the meantime already loaded the current package.
            if app.generation==gen and not app.dead then
                if not doc or not restyle(app,doc) then
                    reload(app)
                end
            end
        end
    end)
    if not finished then swaps[id]=cancel end
end

-- Opens any registered page on its own, with the state in its preview.json.
local previews={}
function Luma.Preview(id,config)
    if not Luma.IsDev() then return nil,"set luma_dev 1 on the server first" end
    if not Luma.AssetInfo(id) then return nil,"unknown project" end
    config=istable(config) and config or {}
    local function size(v,default) return isnumber(v) and v==v and math.Clamp(v,20,8192) or default end
    if previews[id] then previews[id]:Destroy() end
    local app=Luma.Create(id,{width=size(config.width,400),height=size(config.height,300),
        x=isnumber(config.x) and config.x or nil,y=isnumber(config.y) and config.y or nil,
        hud=config.hud==true,draggable=true,resizable=true})
    previews[id]=app
    app.preview=true
    if istable(config.state) then
        local ok,err=pcall(app.SetState,app,config.state)
        if not ok then add(app,"error","preview.json: "..tostring(err):gsub("^.-%.lua:%d+: ","")) end
    end
    return app:Open()
end
function Luma.PreviewOf(id)
    local app=previews[id]
    return app and not app.dead and app or nil
end
-- Change callbacks are not reliable for replicated convars, so the server says when it changes.
net.Receive("luma1.devmode",function()
    timer.Create("Luma.DevMode",0.5,1,function() hook.Run("LumaDevMode",Luma.IsDev()) end)
end)
hook.Add("LumaDevMode","Luma.DevClient",function(on)
    if on then return end
    for id,app in pairs(previews) do app:Destroy() previews[id]=nil end
    problems={}
end)
concommand.Add("luma_problems",function()
    if #problems==0 then Luma.Print("good","No problems reported.") end
    for _,p in ipairs(problems) do
        local kind=p.kind=="warning" and "warn" or "error"
        local message=p.message..(p.count>1 and "  (x"..p.count..")" or "")
        if p.file then Luma.Print(kind,p.app,p.file..(p.line and ":"..p.line or ""),message) else Luma.Print(kind,p.app,message) end
    end
end)
