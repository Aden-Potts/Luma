local App=Luma.Window
local Shared=Luma.Shared
local open={}
local hidden={}
local maxViews=CreateClientConVar("luma_retained_views","3",true,false,"Maximum hidden Luma views",0,32)
local maxSurface=CreateClientConVar("luma_retained_mib","16",true,false,"Hidden view budget using one RGBA surface per view",0,256)
local warmEnabled=CreateClientConVar("luma_warm","1",true,false,"Keep one blank browser ready so new windows open faster",0,1)
local totals={warmHits=0,warmMisses=0,created=0,released=0,resumes=0,expired=0,evicted=0,trimmed=0}
local sweep="Luma.Retention"
local function untrack(app)
    if not app.hiddenAt then return end
    table.RemoveByValue(hidden,app)
    app.hiddenAt,app.expiresAt=nil,nil
    if #hidden==0 then timer.Remove(sweep) end
end
-- Chromium's HTML material rounds each axis independently on the tested client.
local function textureAxis(n)
    local size=1
    while size<n do size=size*2 end
    return size
end
local function sharedBytes()
    local w,h=Shared.Size()
    return textureAxis(w)*textureAxis(h)*4
end
local function area(app)
    if app.renderer=="shared" then return Shared.Size() end
    return ScrW(),ScrH()
end
function App:SurfaceBytes()
    if self.renderer=="shared" then return sharedBytes() end
    if not self.w or not self.h then return 0 end
    return textureAxis(self.w)*textureAxis(self.h)*4
end
local function bytes(app) return app:SurfaceBytes() end
local function hiddenBytes()
    local n=0
    local shared=false
    for _,app in ipairs(hidden) do
        if not app.desktop or not shared then n=n+bytes(app) end
        if app.desktop then shared=true end
    end
    return n
end
-- One unused blank browser with its callback already bound. An app's document is
-- written into it, which skips browser startup and a navigation. Each spare serves
-- one app once and is never returned, so no page state can cross between apps.
local blank="<!doctype html><html><head></head><body></body></html>"
local writeLimit=524288
-- One spare normally. Windows opened together miss it, so each miss raises the
-- target for a while. A session that never does this never pays for a second one.
local spares={}
local extra,extraUntil=0,0
local function target()
    if not warmEnabled:GetBool() then return 0 end
    if extra>0 and SysTime()>=extraUntil then extra=0 end
    return 1+extra
end
local function shrink()
    for i=#spares,1,-1 do if not IsValid(spares[i]) then table.remove(spares,i) end end
    local keep=target()
    while #spares>keep do
        local p=table.remove(spares)
        p:Remove()
    end
    return keep
end
local function prepare()
    local keep=shrink()
    if #spares>=keep or not IsValid(LocalPlayer()) then return end
    local p=vgui.Create("HTML")
    if not IsValid(p) then return end
    spares[#spares+1]=p
    p:SetSize(8,8)
    p:SetAlpha(0)
    p:SetMouseInputEnabled(false)
    p:SetKeyboardInputEnabled(false)
    function p:OnDocumentReady()
        if self.lumaWarm then return end
        self:NewObject("lumaNative")
        self:NewObjectCallback("lumaNative","send")
        self.lumaWarm=true
        self:SetVisible(false)
    end
    p:SetHTML(blank)
    -- One at a time, so refilling never starts several browsers in one frame.
    if #spares<keep then timer.Create("Luma.Warm",0.1,1,prepare) end
end
function App.Prewarm(delay)
    if shrink()<=#spares then return end
    timer.Create("Luma.Warm",delay or 0.1,1,prepare)
end
hook.Add("InitPostEntity","Luma.Warm",function() App.Prewarm(1) end)
cvars.AddChangeCallback("luma_warm",function()
    if warmEnabled:GetBool() then App.Prewarm() else extra=0 shrink() end
end,"Luma.Warm")
-- Callers own the returned panel. It may be a cold browser.
function App.Browser()
    shrink()
    for i,p in ipairs(spares) do
        if p.lumaWarm then
            table.remove(spares,i)
            totals.warmHits=totals.warmHits+1
            p.OnDocumentReady=nil
            p:SetAlpha(255)
            p:SetVisible(true)
            App.Prewarm()
            return p
        end
    end
    totals.warmMisses=totals.warmMisses+1
    if warmEnabled:GetBool() then
        extra,extraUntil=math.min(2,target()),SysTime()+120
        -- Game time can run faster than SysTime, so check again until it has shrunk.
        timer.Create("Luma.WarmShrink",30,0,function()
            shrink()
            if extra==0 then timer.Remove("Luma.WarmShrink") end
        end)
        App.Prewarm()
    end
    return vgui.Create("HTML")
end
-- Returns false when the caller should navigate with SetHTML instead.
function App.Write(panel,doc,after)
    if not panel.lumaWarm or #doc>writeLimit then return false end
    local json=util.TableToJSON({doc})
    if not json then return false end
    json=json:gsub("\226\128\168","\\u2028"):gsub("\226\128\169","\\u2029")
    panel:RunJavascript("document.open();document.write("..json.."[0]);document.close();"..after)
    return true
end
function Luma.Resources()
    local info=table.Copy(totals)
    info.hidden,info.hiddenBytes=#hidden,hiddenBytes()
    info.maxViews,info.maxBytes=maxViews:GetInt(),maxSurface:GetInt()*1048576
    info.active,info.loading=0,0
    for app in pairs(open) do
        if app:IsOpen() then
            info.active=info.active+1
            if not app:IsReady() then info.loading=info.loading+1 end
        end
    end
    info.warm,info.spares=false,0
    for _,p in ipairs(spares) do
        if IsValid(p) and p.lumaWarm then info.warm,info.spares=true,info.spares+1 end
    end
    info.shared=Shared.Stats()
    if info.shared.active then info.shared.bytes=sharedBytes() end
    info.luaKiB=collectgarbage("count")
    return info
end
function Luma.Windows()
    local list={}
    for app in pairs(open) do list[#list+1]=app end
    table.sort(list,function(a,b) return a.serial<b.serial end)
    return list
end
-- Windows with remember=true keep their place between sessions, per screen size.
local placesFile="luma/windows.json"
local places
local function loadPlaces()
    if places then return places end
    local data=util.JSONToTable(file.Read(placesFile,"DATA") or "",false,true)
    places={}
    for key,p in pairs(istable(data) and data or {}) do
        local good=isstring(key) and istable(p)
        for _,name in ipairs({"x","y","w","h"}) do
            local n=good and p[name]
            if not isnumber(n) or n~=n or math.abs(n)>32768 then good=false end
        end
        if good then places[key]={x=p.x,y=p.y,w=p.w,h=p.h,time=isnumber(p.time) and p.time or 0} end
    end
    return places
end
local function placeKey(app)
    local key=app.options.remember
    if not key or app.renderer=="shared" then return end
    return (isstring(key) and key or app.id).."@"..ScrW().."x"..ScrH()
end
local function savePlace(app)
    local key=placeKey(app)
    if not key or not app.moved then return end
    app.moved=nil
    local all=loadPlaces()
    all[key]={x=app.x,y=app.y,w=app.w,h=app.h,time=os.time()}
    while table.Count(all)>200 do
        local oldest
        for k,p in pairs(all) do if k~=key and (not oldest or p.time<all[oldest].time) then oldest=k end end
        all[oldest]=nil
    end
    timer.Create("Luma.Places",1,1,function()
        file.CreateDir("luma")
        file.Write(placesFile,util.TableToJSON(loadPlaces()))
    end)
end
function App.Recall(app)
    local key=placeKey(app)
    local p=key and loadPlaces()[key]
    if not p then return end
    app.x,app.y=p.x,p.y
    if app.options.resizable then app.w,app.h=p.w,p.h end
end
local function release(app)
    untrack(app)
    if app.cancelFetch then app.cancelFetch() app.cancelFetch=nil end
    if app.web then totals.released=totals.released+1 end
    timer.Remove("Luma.Ready."..app.serial)
    app.generation=app.generation+1
    local host=app.host
    app.host,app.web,app.ready,app.sent,app.drag=nil,nil,nil,nil,nil
    app.doc=nil
    app.outbox,app.outboxBytes=nil,0
    app.preparing,app.prepared=nil,nil
    app.dirty=nil
    open[app]=nil
    if app.desktop then Shared.Detach(app)
    elseif IsValid(host) then host:Remove() end
end
local function discard(app,reason)
    if not app.hiddenAt then return end
    release(app)
    totals[reason]=totals[reason]+1
    app.stats.discards=app.stats.discards+1
    hook.Run("LumaDiscarded",app,reason)
end
local function enforce()
    local now=SysTime()
    for i=#hidden,1,-1 do
        local app=hidden[i]
        if app and app.expiresAt and now>=app.expiresAt then discard(app,"expired") end
    end
    local budget=maxSurface:GetInt()*1048576
    while hiddenBytes()>budget do discard(hidden[1],"evicted") end
    -- Shared views live in one browser, so together they use one slot.
    while true do
        local first
        local count,shared=0,false
        for _,app in ipairs(hidden) do
            if not app.desktop then count,first=count+1,first or app
            elseif not shared then count,shared=count+1,true end
        end
        if count<=maxViews:GetInt() then break end
        discard(first or hidden[1],"evicted")
    end
end
function Luma.Trim()
    local copy={}
    for i,app in ipairs(hidden) do copy[i]=app end
    for _,app in ipairs(copy) do discard(app,"trimmed") end
end
-- Hides a live view and puts it under the shared retention limits.
local function hide(app,seconds,closing)
    if app.desktop then Shared.Layout(app,false,closing) else app.host:SetVisible(false) end
    app.hiddenAt=SysTime()
    if seconds then app.expiresAt=app.hiddenAt+seconds end
    hidden[#hidden+1]=app
    if #hidden==1 then timer.Create(sweep,0.25,0,enforce) end
    if bytes(app)>maxSurface:GetInt()*1048576 then discard(app,"evicted") end
    enforce()
end
function App:IsRetained() return self.hiddenAt~=nil end
function App:IsPrepared() return self.prepared==true and self.hiddenAt~=nil end
function App:Release()
    discard(self,"trimmed")
    return self
end
function App:Close()
    if self.dead or not self.visible then return self end
    self:FlushOutbox()
    savePlace(self)
    self.visible=false
    self:ClearQueue()
    self.drag=nil
    local policy=self.options.retain
    if policy and policy~=0 and self.ready and IsValid(self.host) and IsValid(self.web) then
        hide(self,isnumber(policy) and policy or nil,true)
    else release(self) end
    hook.Run("LumaClosed",self)
    return self
end
function App:Destroy()
    if self.dead then return end
    local active=self.visible
    self.dead,self.visible=true,false
    release(self)
    self.handlers,self.state,self.values,self.parts,self.full={},nil,{},{},nil
    self:ClearQueue()
    if active then hook.Run("LumaClosed",self) end
end
local function fail(app,why)
    if not Luma.IsDev() then Luma.Print("error",app.id,why) end
    release(app)
    app.stats.errors=app.stats.errors+1
    app.visible=false
    app:ClearQueue()
    hook.Run("LumaError",app,why)
end
function App:SetPos(x,y)
    local sw,sh=area(self)
    self.x,self.y=math.floor(x),math.floor(y)
    if IsValid(self.host) then
        self.x=math.Clamp(self.x,0,math.max(0,sw-self.w))
        self.y=math.Clamp(self.y,0,math.max(0,sh-self.h))
        if self.desktop then Shared.Layout(self) else self.host:SetPos(self.x,self.y) end
    end
    return self
end
function App:Resize(w,h)
    local sw,sh=area(self)
    local o=self.options
    self.w=math.Clamp(math.floor(w),math.min(sw,math.max(1,o.minWidth or 100)),sw)
    self.h=math.Clamp(math.floor(h),math.min(sh,math.max(1,o.minHeight or 80)),sh)
    if IsValid(self.host) then
        if not self.desktop then self.host:SetSize(self.w,self.h) end
        self:SetPos(self.x or o.x or (sw-self.w)/2,self.y or o.y or (sh-self.h)/2)
    end
    if self.hiddenAt then enforce() end
    return self
end
function App:Center()
    local sw,sh=area(self)
    if IsValid(self.host) then self:SetPos((sw-self.w)/2,(sh-self.h)/2) end
    return self
end
function App:Focus()
    if self:IsOpen() and self.interactive then
        if self.desktop then Shared.Layout(self,true) return self end
        self.host:MakePopup()
        self.host:MoveToFront()
        if IsValid(self.web) then self.web:RequestFocus() end
    end
    return self
end
function App:SetInteractive(enable)
    self.interactive=enable==true
    self.drag=nil
    if self.preparing then return self end
    if self.desktop then Shared.Layout(self,self.interactive) return self end
    for _,panel in ipairs({self.host,self.web~=self.host and self.web or nil}) do
        if IsValid(panel) then
            panel:SetKeyboardInputEnabled(self.interactive)
            panel:SetMouseInputEnabled(self.interactive)
        end
    end
    return self:Focus()
end
function App:BeginMove(kind)
    local resize=kind=="luma:resize"
    if not self.interactive or not input.IsMouseDown(MOUSE_LEFT) then return end
    if resize and not self.options.resizable or not resize and not self.options.draggable then return end
    self.drag={resize=resize,x=gui.MouseX(),y=gui.MouseY(),left=self.x,top=self.y,w=self.w,h=self.h}
end
-- Forgets a remembered place and returns to the starting position and size.
function App:ResetPlace()
    local key=placeKey(self)
    if key and loadPlaces()[key] then
        self.moved=true
        savePlace(self)
        places[key]=nil
    end
    self.x,self.y=nil,nil
    return self:Resize(self.options.width or 720,self.options.height or 480)
end
local function snapTo(value,size,limit)
    for _,edge in ipairs({0,(limit-size)/2,limit-size}) do
        if math.abs(value-edge)<=12 then return edge end
    end
    return value
end
local function update(app)
    local d=app.drag
    if not d then return end
    if not input.IsMouseDown(MOUSE_LEFT) or not system.HasFocus() then
        app.drag=nil
        savePlace(app)
        return
    end
    local dx,dy=gui.MouseX()-d.x,gui.MouseY()-d.y
    if d.resize then
        local sw,sh=area(app)
        app:Resize(math.min(sw-d.left,d.w+dx),math.min(sh-d.top,d.h+dy))
    else
        local x,y=d.left+dx,d.top+dy
        -- Hold Alt to place a window freely.
        if app.options.snap and not input.IsKeyDown(KEY_LALT) then
            local sw,sh=area(app)
            x,y=snapTo(x,app.w,sw),snapTo(y,app.h,sh)
        end
        app:SetPos(x,y)
    end
    if dx~=0 or dy~=0 then app.moved=true end
end
local function mount(app,doc)
    app.doc=Luma.IsDev() and doc or nil
    if doc:find("<!--luma:jquery-->",1,true) then
        local jq=file.Read("html/js/thirdparty/jquery.js","GAME")
        if not jq or #jq==0 then return fail(app,"local jQuery unavailable") end
        doc=doc:gsub("<!%-%-luma:jquery%-%->",function() return "<script data-luma-jquery>"..jq.."\n</script>" end,1)
    end
    if app.desktop then
        app.web=app.host
        totals.created=totals.created+1
        local route=app.route
        timer.Create("Luma.Ready."..app.serial,20,1,function()
            if app.route==route and not app.ready then fail(app,"shared frame timeout") end
        end)
        Shared.Mount(app,doc)
        return
    end
    local native=app.renderer=="native"
    local web=native and app.host or vgui.Create("DHTML",app.host)
    if not IsValid(web) then return fail(app,"browser unavailable") end
    totals.created=totals.created+1
    app.web=web
    if not native then
        web:Dock(FILL)
        web:SetAllowLua(false)
    end
    local input=app.interactive and not app.preparing
    web:SetMouseInputEnabled(input)
    web:SetKeyboardInputEnabled(input)
    function web:OnBeginLoadingDocument()
        if self==app.web and self.bound then fail(app,"navigation blocked") end
    end
    local function receive(raw)
        if app.web==web and web.bound and IsValid(web) then app:Receive(raw) end
    end
    if native then
        -- A single named capability. No console-to-Lua execution or dynamic dispatch.
        function web:OnCallback(object,method,args)
            if object~="lumaNative" or method~="send" or not istable(args)
                or #args~=1 or not isstring(args[1]) then return end
            receive(args[1])
        end
    end
    function web:OnDocumentReady()
        if self~=app.web or self.bound then return end
        self.bound=true
        if native then
            self:NewObject("lumaNative")
            self:NewObjectCallback("lumaNative","send")
            self:RunJavascript("window.Luma._connect();")
        else
            self:AddFunction("lumaNative","send",receive)
            self:QueueJavascript("window.Luma._connect();")
        end
    end
    timer.Create("Luma.Ready."..app.serial,12,1,function()
        if app.web==web and not app.ready then fail(app,"browser did not become ready") end
    end)
    if native and App.Write(web,doc,"window.Luma._start();") then
        web.bound=true
        app:Prime()
    else web:SetHTML(doc) end
end
function App:Open()
    assert(not self.dead,"cannot reopen a destroyed application")
    if self.hiddenAt then
        enforce()
        if self.hiddenAt and not IsValid(self.web) then discard(self,"evicted") end
        untrack(self)
    end
    local wasOpen=self:IsOpen()
    local first=self.prepared or self.preparing
    self.visible=true
    self.prepared,self.preparing=nil,nil
    if IsValid(self.host) then
        if first then
            if not self.desktop then self.host:SetAlpha(255) self.host:SetVisible(true) end
            self:SetInteractive(self.interactive)
        elseif self.desktop then Shared.Layout(self,self.interactive)
        else self.host:SetVisible(true) self:Focus() end
        self:Flush()
        if first then
            -- The handshake already happened out of sight. Report it now.
            if self:IsReady() then hook.Run("LumaOpened",self) end
        elseif not wasOpen and self:IsReady() then
            totals.resumes=totals.resumes+1
            self.stats.resumes=self.stats.resumes+1
            hook.Run("LumaResumed",self)
        end
        return self
    end
    return self:Mount()
end
-- Mount and paint out of sight, so the first Open costs the same as a reopen.
function App:Prepare()
    assert(not self.dead,"cannot prepare a destroyed application")
    if IsValid(self.host) or self.renderer=="dhtml" then return self end
    -- Skip work that the retention limits would discard straight away.
    local w,h=self.w or self.options.width or 720,self.h or self.options.height or 480
    local size=self.renderer=="shared" and sharedBytes() or textureAxis(w)*textureAxis(h)*4
    if maxViews:GetInt()==0 or size>maxSurface:GetInt()*1048576 then return self end
    self.preparing=true
    return self:Mount()
end
function App.Settle(app)
    -- Leave time for a first layout and paint before hiding the browser.
    local gen=app.generation
    timer.Simple(0.15,function()
        if app.generation~=gen or not app.preparing or not IsValid(app.host) then return end
        app.preparing,app.prepared=nil,true
        hide(app)
    end)
end
local autoPrepare={}
function App.QueuePrepare(app)
    autoPrepare[#autoPrepare+1]=app
    -- One at a time, so joining never creates several browsers in one frame.
    if timer.Exists("Luma.Prepare") then return end
    timer.Create("Luma.Prepare",0.25,0,function()
        if not IsValid(LocalPlayer()) or not Luma.HasCatalog() then return end
        local next=table.remove(autoPrepare,1)
        if not next then timer.Remove("Luma.Prepare") return end
        if not next.dead and Luma.AssetInfo(next.id) then next:Prepare() end
    end)
end
function App:Mount()
    self.started=SysTime()
    local host,why
    if self.renderer=="shared" then host,why=Shared.Acquire(self,update,fail)
    elseif self.renderer=="native" then host=App.Browser()
    else host=vgui.Create("EditablePanel") end
    if not IsValid(host) then fail(self,why or "renderer unavailable") return self end
    self.host=host
    open[self]=true
    self:Resize(self.w or self.options.width or 720,self.h or self.options.height or 480)
    if self.preparing and not self.desktop then
        host:SetAlpha(0)
        host:SetMouseInputEnabled(false)
        host:SetKeyboardInputEnabled(false)
    end
    self:SetInteractive(self.interactive)
    if self.renderer=="dhtml" then
        host.OnKeyCodePressed=function(_,key) if key==KEY_ESCAPE then self:Close() end end
    end
    if not self.desktop then
        host.Think=function() update(self) end
        host.OnRemove=function(panel)
            if self.host~=panel then return end
            local active=self.visible
            self.host=nil
            self.visible=false
            self:ClearQueue()
            release(self)
            if active then hook.Run("LumaClosed",self) end
        end
    end
    local gen=self.generation
    local finished=false
    local cancel=Luma.Fetch(self.id,function(doc,why)
        finished=true
        if self.generation~=gen or not self:IsLive() then return end
        self.cancelFetch=nil
        if not doc then return fail(self,why) end
        mount(self,doc)
    end)
    if not finished and gen==self.generation then self.cancelFetch=cancel end
    return self
end
function App:Toggle()
    if self:IsOpen() then return self:Close() end
    return self:Open()
end
function App:Reload()
    local active,ahead=self:IsOpen(),self.prepared or self.preparing
    release(self)
    if active then self:Open() elseif ahead then self:Prepare() end
    return self
end
hook.Add("LumaAssetChanged","Luma.Reload",function(id)
    -- Developer mode swaps stylesheets in place when nothing else changed.
    if Luma.IsDev() and Luma.HotSwap then return Luma.HotSwap(id) end
    for _,app in ipairs(Luma.Windows()) do if app.id==id then app:Reload() end end
end)
hook.Add("OnScreenSizeChanged","Luma.Clamp",function()
    for _,app in ipairs(Luma.Windows()) do app:Resize(app.w,app.h) end
end)
hook.Add("ShutDown","Luma.Windows",function()
    timer.Remove("Luma.Warm")
    timer.Remove("Luma.WarmShrink")
    for _,p in ipairs(spares) do if IsValid(p) then p:Remove() end end
    spares={}
    for _,app in ipairs(Luma.Windows()) do app:Destroy() end
end)
