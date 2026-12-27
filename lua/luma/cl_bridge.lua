local App=Luma.Window or {}
App.__index=App
Luma.Window=App
local limits=Luma.Limits
local serial=App.serialCounter or 0
local function eventName(name)
    return isstring(name) and #name<=64 and name:match("^[A-Za-z][A-Za-z0-9_:.-]*$") and name:sub(1,5)~="luma:"
end
local function outbound(name)
    return eventName(name) and name~="state" and name~="patch" and name~="ready"
end

-- Reject lossy values before GMod silently drops them. Tables must be objects or dense arrays.
local function validate(value,depth,left)
    if istable(value) then
        assert(depth<24,"Luma JSON too deep or cyclic")
        local n,top=0,0
        for key,v in pairs(value) do
            left=left-1
            assert(left>=0,"too many Luma JSON fields")
            if isnumber(key) then
                assert(key>0 and key%1==0,"invalid array index")
                top=math.max(top,key)
            else
                assert(isstring(key) and not key:find("\0",1,true),"invalid object key")
            end
            n=n+1
            left=validate(v,depth+1,left)
        end
        assert(top==0 or (top==n and #value==n),"expected dense array or object")
    elseif isnumber(value) then
        assert(value==value and math.abs(value)<math.huge,"invalid JSON number")
    elseif isstring(value) then
        assert(#value<=limits.packet and not value:find("\0",1,true),"invalid or oversized string")
    else assert(isbool(value),"expected a JSON value") end
    return left
end
local function encode(packet)
    validate(packet,0,4096)
    local json=util.TableToJSON(packet)
    assert(json and #json<=limits.packet,"Luma packet exceeds 64 KiB")
    return json
end
-- Keep the start of successive scripts distinct. Similar long strings can be
-- expensive to construct in GLua. Only a private integer enters the comment.
local sequence=0
local function deliver(app,json,count)
    local s=app.stats
    s.sent=s.sent+(count or 1)
    s.callsOut=s.callsOut+1
    s.bytesOut=s.bytesOut+#json
    -- Parse a string as JSON. Object keys such as __proto__ stay ordinary own properties.
    local safe=json:gsub("\\","\\\\"):gsub("'","\\'"):gsub("\226\128\168","\\u2028"):gsub("\226\128\169","\\u2029")
    sequence=(sequence+1)%1000000
    local prefix="//"..string.reverse(tostring(sequence)).."\n"
    if app.renderer=="shared" then
        return Luma.Shared.Packet(app,prefix,safe)
    end
    local script=prefix.."window.Luma._receive(JSON.parse('"..safe.."'));"
    if app.renderer=="native" then app.web:RunJavascript(script)
    else app.web:QueueJavascript(script) end
end
local function send(app,packet,count)
    local json=encode(packet)
    if app:IsReady() then
        app:Flush()
        deliver(app,json,count)
    else
        assert(#app.queue<64 and app.queuedBytes+#json<=262144,"Luma startup queue full")
        app.queue[#app.queue+1]={json,count}
        app.queuedBytes=app.queuedBytes+#json
    end
    return app
end
function App:ClearQueue()
    self.queue,self.queuedBytes={},0
end
function App:Flush()
    if not self:IsReady() then return self end
    if self.state and self.state~=self.sent then
        local packet=self.state
        if self.sent and self.dirty then
            local delta,remove={},{}
            for key in pairs(self.dirty) do
                if self.values[key]==nil then remove[#remove+1]=key
                else delta[key]=self.values[key] end
            end
            local patch=util.TableToJSON({name="luma:patch",data={set=delta,remove=#remove>0 and remove or nil}})
            if patch and #patch<=limits.packet then packet=patch end
        end
        deliver(self,packet)
        self.sent=self.state
    end
    self.dirty=nil
    if #self.queue>0 then
        for _,item in ipairs(self.queue) do deliver(self,item[1],item[2]) end
        self:ClearQueue()
    end
    return self
end
local defaultRenderer=CreateClientConVar("luma_renderer","native",true,false,"Default for new views: native or dhtml")
function Luma.Create(id,options)
    assert(Luma.ValidID(id),"invalid application ID")
    assert(options==nil or istable(options),"expected window options")
    local policy=options and options.retain
    assert(policy==nil or isbool(policy) or (isnumber(policy) and policy>=0 and policy<math.huge),
        "retain must be a boolean or finite non-negative seconds")
    serial=serial+1
    App.serialCounter=serial
    options=table.Copy(options or {})
    local renderer=options.renderer or (defaultRenderer:GetString()=="dhtml" and "dhtml" or "native")
    assert(renderer=="native" or renderer=="dhtml" or renderer=="shared","unknown renderer")
    assert(id~="luma_desktop","reserved desktop package")
    return setmetatable({id=id,serial=serial,renderer=renderer,options=options,handlers={},queue={},queuedBytes=0,
        interactive=not options.hud,generation=0,values={},stats={renderer=renderer,sent=0,received=0,bytesOut=0,
        bytesIn=0,callsOut=0,callsIn=0,rejected=0,errors=0,opens=0,resumes=0,discards=0,suppressed=0,readyMs=0}},App)
end
function App:Stats() return table.Copy(self.stats) end
function App:IsOpen() return self.visible==true and IsValid(self.host) end
function App:IsReady() return self:IsOpen() and self.ready==true and IsValid(self.web) end
function App:On(name,fn)
    assert(not self.dead and eventName(name) and isfunction(fn),"invalid event handler")
    self.handlers[name]=fn
    return self
end
-- Pull only one bounded page at a time. The provider never needs the full dataset.
function App:Provide(name,fn)
    assert(isfunction(fn),"expected a page provider")
    return self:On(name,function(query,view)
        if not istable(query) or not isnumber(query.offset) or query.offset%1~=0 or query.offset<0
            or query.offset>2147483647 or not isnumber(query.limit) or query.limit%1~=0
            or query.limit<1 or query.limit>256 then
            return {failure="Invalid page range"}
        end
        local rows,done=fn(query.offset,query.limit,query.filter,view)
        if not istable(rows) or #rows>query.limit or not table.IsSequential(rows)
            or not isbool(done) or (#rows==0 and not done) then
            return {failure="Invalid page result"}
        end
        -- Empty Lua tables have ambiguous JSON shape. Omit the final empty array.
        return {rows=#rows>0 and rows or nil,done=done,offset=query.offset}
    end)
end
function App:Off(name)
    self.handlers[name]=nil
    return self
end
-- JSON object key order varies across otherwise identical Lua tables.
local function equal(a,b)
    if a==b then return true end
    if not istable(a) or not istable(b) then return false end
    for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
function App:SetState(data)
    assert(not self.dead and istable(data),"expected a state table")
    for k in pairs(data) do assert(isstring(k),"expected named state keys") end
    local packet=encode({name="state",data=data})
    if self.state and (packet==self.state or equal(self.values,data)) then self.stats.suppressed=self.stats.suppressed+1
    else self.state,self.values,self.dirty=packet,table.Copy(data),nil end
    return self:Flush()
end
function App:GetState() return table.Copy(self.values) end
function App:Patch(delta,remove,defer)
    assert(not self.dead and istable(delta),"expected a state patch")
    local nextState,keys={},{}
    for k,v in pairs(self.values) do nextState[k]=v end
    for k,v in pairs(delta) do
        assert(isstring(k),"expected named state keys")
        nextState[k],keys[k]=v,true
    end
    if remove then
        assert(istable(remove) and table.IsSequential(remove),"expected a key list")
        for _,k in ipairs(remove) do
            assert(isstring(k),"invalid removal key")
            nextState[k],keys[k]=nil,true
        end
    end
    local packet=encode({name="state",data=nextState})
    if not self.state or packet~=self.state and not equal(self.values,nextState) then
        for k in pairs(keys) do if istable(nextState[k]) then nextState[k]=table.Copy(nextState[k]) end end
        self.values,self.state=nextState,packet
        self.dirty=self.dirty or {}
        for k in pairs(keys) do self.dirty[k]=true end
    else self.stats.suppressed=self.stats.suppressed+1 end
    if not defer then return self:Flush() end
    if self:IsReady() and not self.scheduled then
        self.scheduled=true
        timer.Simple(0,function() self.scheduled=nil self:Flush() end)
    end
    return self
end
function App:Schedule(delta,remove) return self:Patch(delta,remove,true) end
function App:Emit(name,data)
    assert(not self.dead and outbound(name),"invalid or reserved event")
    return send(self,{name=name,data=data},1)
end
function App:Batch(events)
    assert(not self.dead and istable(events) and #events>=1 and #events<=limits.batch
        and table.IsSequential(events),"expected 1-64 events")
    local clean={}
    for i,v in ipairs(events) do
        assert(istable(v) and outbound(v.name),"invalid batch event")
        clean[i]={name=v.name,data=v.data}
    end
    return send(self,{name="luma:batch",data=clean},#clean)
end

local function invoke(app,name,data,id)
    local fn=app.handlers[name]
    local web=app.web
    local result,err
    app.stats.received=app.stats.received+1
    if not fn then
        app.stats.rejected=app.stats.rejected+1
        err="Unknown event"
    else
        local ok,value=pcall(fn,data,app)
        if ok then result=value
        else
            app.stats.errors=app.stats.errors+1
            print("[Luma] "..app.id.."/"..name..": "..tostring(value))
            err="Handler failed"
        end
    end
    if id>0 and app.web==web and app:IsReady() then
        local ok,json=pcall(encode,{id=id,data=result,error=err})
        if not ok then app.stats.errors=app.stats.errors+1 end
        deliver(app,ok and json or encode({id=id,error="Invalid response"}))
    end
end
function App:Receive(raw)
    local s=self.stats
    local function reject() s.rejected=s.rejected+1 end
    s.callsIn=s.callsIn+1
    if not self:IsOpen() or not isstring(raw) or #raw>limits.packet then return reject() end
    s.bytesIn=s.bytesIn+#raw
    local msg=util.JSONToTable(raw,false,true)
    if not istable(msg) or not isstring(msg.name) then return reject() end
    local name,id=msg.name,msg.id
    if name=="luma:ready" then
        if self.ready then return reject() end
        self.ready=true
        s.opens=s.opens+1
        s.readyMs=(SysTime()-self.started)*1000
        timer.Remove("Luma.Ready."..self.serial)
        self:Flush()
        hook.Run("LumaOpened",self)
        return
    end
    if not self.ready then return reject() end
    if name=="luma:close" then self:Close() return end
    if name=="luma:drag" or name=="luma:resize" then self:BeginMove(name) return end
    if name=="luma:batch" then
        local events=msg.data
        if id~=0 or not istable(events) or #events<1 or #events>limits.batch
            or not table.IsSequential(events) then return reject() end
        for _,v in ipairs(events) do
            if not istable(v) or not eventName(v.name) or v.id~=nil then return reject() end
        end
        local gen=self.generation
        for _,v in ipairs(events) do
            if gen~=self.generation or not self:IsReady() then break end
            invoke(self,v.name,v.data,0)
        end
        return
    end
    if not eventName(name) or not isnumber(id) or id<0 or id>2147483647 or id%1~=0 then return reject() end
    invoke(self,name,msg.data,id)
end
