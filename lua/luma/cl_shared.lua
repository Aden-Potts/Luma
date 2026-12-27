-- A single centered HTML surface, with one sandboxed document per app.
local Shared={}
Luma.Shared=Shared
local current
local width,height
function Shared.Size()
    return math.min(width or ScrW(),ScrW()),math.min(height or ScrH(),ScrH())
end
function Shared.SetSize(w,h)
    assert(not current,"close and release shared views before changing the workspace")
    local function valid(n) return isnumber(n) and n>=1 and n<math.huge and n%1==0 end
    assert((w==nil and h==nil) or (valid(w) and valid(h)),"expected positive integer dimensions")
    width,height=w,h
end
local function bounds(panel)
    local w,h=Shared.Size()
    if panel:GetWide()~=w or panel:GetTall()~=h then panel:SetSize(w,h) end
    panel:SetPos(math.floor((ScrW()-w)/2),math.floor((ScrH()-h)/2))
end
local created,released=0,0
local function send(d,key,op,json)
    if not (d.ready or d.written) or not IsValid(d.panel) then return end
    d.panel:RunJavascript("window.LumaDesktop.apply('"..key.."','"..op.."',"..(json or "null")..");")
end
local function geometry(app,focus)
    return util.TableToJSON({x=app.x,y=app.y,w=app.w,h=app.h,
        visible=app.visible==true,ahead=(app.preparing or app.prepared)==true,linger=app.lingering==true,input=app.interactive,focus=focus==true})
end
local function refresh(d,focus)
    local panel=d.panel
    if not IsValid(panel) then return end
    local visible,input,ahead=false,false,false
    for _,v in pairs(d.views) do
        ahead=ahead or v.preparing==true
        if v.visible then
            visible=true
            input=input or v.interactive
        end
    end
    -- Another view is about to show. Hide the one that was left drawn first.
    if visible then
        for _,v in pairs(d.views) do
            if v.lingering then
                v.lingering=nil
                if not v.visible then send(d,v.route,"layout",geometry(v)) end
            end
        end
    end
    -- Stay mounted but transparent while the only views are being prepared.
    panel:SetVisible(visible or ahead)
    panel:SetAlpha(visible and 255 or 0)
    if input and (focus or not d.input) then
        panel:MakePopup()
        panel:MoveToFront()
        panel:RequestFocus()
    end
    panel:SetMouseInputEnabled(input)
    panel:SetKeyboardInputEnabled(input)
    d.input=input
end
function Shared.Layout(app,focus,closing)
    local d=app.desktop
    if not d then return end
    bounds(d.panel)
    refresh(d,focus and app.visible and app.interactive)
    -- Any change to the shell costs a browser frame, and new content waits for the
    -- next one. When the last visible view closes, hiding the panel is enough. Its
    -- frame stays drawn, so reopening it is as quick as a native window.
    if closing then
        app.lingering=true
        for _,v in pairs(d.views) do if v.visible then app.lingering=nil end end
    end
    if app.mounted then send(d,app.route,"layout",geometry(app,focus)) end
end
function Shared.Packet(app,prefix,safe)
    app.web:RunJavascript(prefix.."window.LumaDesktop.apply('"..app.route.."','packet','"..safe.."');")
end
local function mount(d,app)
    if not (d.ready or d.written) or not app.sharedDoc then return end
    local doc=app.sharedDoc
    app.sharedDoc=nil
    send(d,app.route,"begin")
    -- Bound individual browser commands and keep UTF-8 code points intact.
    local i=1
    while i<=#doc do
        local last=math.min(i+24575,#doc)
        while last<#doc and doc:byte(last+1)>=128 and doc:byte(last+1)<192 do
            last=last-1
            if last<i then d.fail(app,"invalid UTF-8 in shared document") return end
        end
        local chunk=util.TableToJSON({doc:sub(i,last)})
        if not chunk then d.fail(app,"failed to encode shared document") return end
        chunk=chunk:gsub("\226\128\168","\\u2028"):gsub("\226\128\169","\\u2029")
        send(d,app.route,"chunk",chunk.."[0]")
        i=last+1
    end
    app.mounted=true
    send(d,app.route,"mount",geometry(app,app.interactive))
end
function Shared.Mount(app,doc)
    app.sharedDoc=doc
    mount(app.desktop,app)
end
function Shared.Detach(app)
    local d=app.desktop
    if not d then return end
    local key=app.route
    d.views[key]=nil
    app.route,app.desktop,app.mounted,app.sharedDoc,app.lingering=nil,nil,nil,nil,nil
    if next(d.views) then
        if not d.closing then
            send(d,key,"drop")
            refresh(d,false)
        end
        return
    end
    if current==d then current=nil end
    released=released+1
    if d.cancel then d.cancel() end
    if not d.removed and IsValid(d.panel) then d.panel:Remove() end
end
local function shutdown(d,reason)
    if current~=d or d.closing then return end
    d.closing=true
    current=nil
    local list={}
    for _,app in pairs(d.views) do list[#list+1]=app end
    for _,app in ipairs(list) do if app.desktop==d then d.fail(app,reason) end end
end
local function mountAll(d)
    for _,app in ipairs(Luma.Windows()) do if app.desktop==d then mount(d,app) end end
end
local function start(d,update)
    local p=d.panel
    bounds(p)
    function p:Think()
        for _,app in pairs(d.views) do if app.drag then update(app) end end
    end
    function p:OnRemove()
        d.removed=true
        shutdown(d,"shared host removed")
    end
    function p:OnBeginLoadingDocument()
        if d.bound then shutdown(d,"shared navigation blocked") end
    end
    local function bind()
        d.bound=true
        p:NewObject("lumaDesktop")
        p:NewObjectCallback("lumaDesktop","send")
    end
    function p:OnDocumentReady()
        if current~=d or d.bound then return end
        bind()
        self:RunJavascript("window.LumaDesktop.start();")
    end
    function p:OnCallback(object,method,args)
        if current~=d or not d.bound or object~="lumaDesktop" or method~="send" or
            not istable(args) or #args~=3 or not isstring(args[3]) or not isstring(args[1]) or not isstring(args[2]) then return end
        local key,raw=args[1],args[2]
        if key=="shell" and raw=="ready" and not d.ready then
            if #args[3]~=48 or not args[3]:match("^[a-f0-9]+$") then return end
            d.capability=args[3]
            d.ready=true
            mountAll(d)
            return
        end
        if not d.ready or args[3]~=d.capability then return end
        local app=d.views[key]
        if not app or not app.mounted then return end
        if raw=="navigation" then return d.fail(app,"shared frame navigated") end
        app:Receive(raw)
    end
    local finished=false
    local cancel=Luma.Fetch("luma_desktop",function(doc,why)
        finished=true
        if current~=d then return end
        if not doc then shutdown(d,why or "shell unavailable") return end
        if p.lumaWarm then
            bind()
            if Luma.Window.Write(p,doc,"window.LumaDesktop.start();") then
                -- Browser calls run in order, so views can mount without waiting
                -- for the shell to report back. Callbacks still need its credential.
                d.written=true
                mountAll(d)
                return
            end
            d.bound=false
        end
        p:SetHTML(doc)
    end)
    if not finished then d.cancel=cancel end
end
function Shared.Acquire(app,update,fail)
    if not current then
        local p=Luma.Window.Browser()
        if not IsValid(p) then return end
        created=created+1
        current={panel=p,views={},fail=fail}
        start(current,update)
        if not current then return nil,"shared shell unavailable" end
    end
    if table.Count(current.views)>=16 then return nil,"shared view limit reached" end
    app.route=app.serial.."."..app.generation
    app.desktop=current
    current.views[app.route]=app
    return current.panel
end
function Shared.Stats()
    local w,h=Shared.Size()
    return {width=w,height=h,configuredWidth=width,configuredHeight=height,
        created=created,released=released,views=current and table.Count(current.views) or 0,
        active=current~=nil,ready=current and current.ready or false}
end
