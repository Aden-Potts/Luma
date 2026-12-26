local App=Luma.Window
local open={}
function Luma.Windows()
    local list={}
    for app in pairs(open) do list[#list+1]=app end
    table.sort(list,function(a,b) return a.serial<b.serial end)
    return list
end
local function release(app)
    timer.Remove("Luma.Ready."..app.serial)
    app.generation=app.generation+1
    local host=app.host
    app.host,app.web,app.ready,app.sent,app.drag=nil,nil,nil,nil,nil
    app.dirty=nil
    open[app]=nil
    if IsValid(host) then host:Remove() end
end
function App:Close()
    if self.dead or not self.visible then return self end
    self.visible=false
    self:ClearQueue()
    self.drag=nil
    if self.options.retain and self.ready and IsValid(self.host) and IsValid(self.web) then
        self.host:SetVisible(false)
    else release(self) end
    hook.Run("LumaClosed",self)
    return self
end
function App:Destroy()
    if self.dead then return end
    local active=self.visible
    self.dead,self.visible=true,false
    release(self)
    self.handlers,self.state,self.values={},nil,{}
    self:ClearQueue()
    if active then hook.Run("LumaClosed",self) end
end
local function fail(app,why)
    print("[Luma] "..app.id..": "..why)
    release(app)
    app.stats.errors=app.stats.errors+1
    app.visible=false
    app:ClearQueue()
    hook.Run("LumaError",app,why)
end
function App:SetPos(x,y)
    self.x,self.y=math.floor(x),math.floor(y)
    if IsValid(self.host) then
        self.x=math.Clamp(self.x,0,math.max(0,ScrW()-self.host:GetWide()))
        self.y=math.Clamp(self.y,0,math.max(0,ScrH()-self.host:GetTall()))
        self.host:SetPos(self.x,self.y)
    end
    return self
end
function App:Resize(w,h)
    local o=self.options
    self.w=math.Clamp(math.floor(w),math.min(ScrW(),math.max(1,o.minWidth or 100)),ScrW())
    self.h=math.Clamp(math.floor(h),math.min(ScrH(),math.max(1,o.minHeight or 80)),ScrH())
    if IsValid(self.host) then
        self.host:SetSize(self.w,self.h)
        self:SetPos(self.x or o.x or (ScrW()-self.w)/2,self.y or o.y or (ScrH()-self.h)/2)
    end
    return self
end
function App:Center()
    if IsValid(self.host) then self:SetPos((ScrW()-self.w)/2,(ScrH()-self.h)/2) end
    return self
end
function App:Focus()
    if self:IsOpen() and self.interactive then
        self.host:MakePopup()
        self.host:MoveToFront()
        if IsValid(self.web) then self.web:RequestFocus() end
    end
    return self
end
function App:SetInteractive(enable)
    self.interactive=enable==true
    self.drag=nil
    for _,panel in ipairs({self.host,self.web}) do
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
local function update(app)
    local d=app.drag
    if not d then return end
    if not input.IsMouseDown(MOUSE_LEFT) or not system.HasFocus() then app.drag=nil return end
    local dx,dy=gui.MouseX()-d.x,gui.MouseY()-d.y
    if d.resize then
        app:Resize(math.min(ScrW()-d.left,d.w+dx),math.min(ScrH()-d.top,d.h+dy))
    else app:SetPos(d.left+dx,d.top+dy) end
end
local function mount(app,doc)
    if doc:find("<!--luma:jquery-->",1,true) then
        local jq=file.Read("html/js/thirdparty/jquery.js","GAME")
        if not jq or #jq==0 then return fail(app,"local jQuery unavailable") end
        doc=doc:gsub("<!%-%-luma:jquery%-%->",function() return "<script>"..jq.."\n</script>" end,1)
    end
    local web=vgui.Create("DHTML",app.host)
    if not IsValid(web) then return fail(app,"DHTML unavailable") end
    app.web=web
    web:Dock(FILL)
    web:SetAllowLua(false)
    web:SetMouseInputEnabled(app.interactive)
    web:SetKeyboardInputEnabled(app.interactive)
    function web:OnBeginLoadingDocument()
        if self==app.web and self.bound then fail(app,"navigation blocked") end
    end
    function web:OnDocumentReady()
        if self~=app.web or self.bound then return end
        self.bound=true
        self:AddFunction("lumaNative","send",function(raw)
            if app.web==self then app:Receive(raw) end
        end)
        self:QueueJavascript("window.Luma._connect();")
    end
    timer.Create("Luma.Ready."..app.serial,12,1,function()
        if app.web==web and not app.ready then fail(app,"browser did not become ready") end
    end)
    web:SetHTML(doc)
end
function App:Open()
    assert(not self.dead,"cannot reopen a destroyed application")
    local wasOpen=self:IsOpen()
    self.visible=true
    if IsValid(self.host) then
        self.host:SetVisible(true)
        self:Focus():Flush()
        if not wasOpen and self:IsReady() then hook.Run("LumaResumed",self) end
        return self
    end
    self.started=SysTime()
    local host=vgui.Create("EditablePanel")
    self.host=host
    open[self]=true
    self:Resize(self.w or self.options.width or 720,self.h or self.options.height or 480)
    self:SetInteractive(self.interactive)
    host.OnKeyCodePressed=function(_,key) if key==KEY_ESCAPE then self:Close() end end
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
    local gen=self.generation
    Luma.Fetch(self.id,function(doc,why)
        if self.generation~=gen or not self:IsOpen() then return end
        if not doc then return fail(self,why) end
        mount(self,doc)
    end)
    return self
end
function App:Reload()
    local active=self:IsOpen()
    release(self)
    if active then self:Open() end
    return self
end
hook.Add("LumaAssetChanged","Luma.Reload",function(id)
    for _,app in ipairs(Luma.Windows()) do if app.id==id then app:Reload() end end
end)
hook.Add("OnScreenSizeChanged","Luma.Clamp",function()
    for app in pairs(open) do app:Resize(app.w,app.h) end
end)
hook.Add("ShutDown","Luma.Windows",function()
    for _,app in ipairs(Luma.Windows()) do app:Destroy() end
end)
