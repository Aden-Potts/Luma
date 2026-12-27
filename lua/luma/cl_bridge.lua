local App=Luma.Window or {}
App.__index=App
Luma.Window=App
local limits=Luma.Limits
local serial=App.serialCounter or 0
local function eventName(name)
    return isstring(name) and #name<=64 and name:match("^[A-Za-z][A-Za-z0-9_:.-]*$") and name:sub(1,5)~="luma:"
end
-- Names repeat constantly. Remember a bounded set of valid ones.
local known,knownCount={},0
local function outbound(name)
    if name~=nil and known[name] then return true end
    if not eventName(name) or name=="state" or name=="patch" or name=="ready" then return false end
    if knownCount<256 then known[name],knownCount=true,knownCount+1 end
    return true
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
local function dispatch(app,json)
    app.stats.callsOut=app.stats.callsOut+1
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
-- The first packet in a frame leaves immediately. Later ones share one browser
-- call at the end of that frame, in order. A lone click gains no latency.
local pending={}
local function drain(app)
    local out=app.outbox
    if not out then return end
    app.outbox,app.outboxBytes=nil,0
    if not IsValid(app.web) then return end
    dispatch(app,#out==1 and out[1] or "["..table.concat(out,",").."]")
end
function App:FlushOutbox() drain(self) end
local function drainAll()
    if #pending==0 then return end
    local list=pending
    pending={}
    for _,app in ipairs(list) do drain(app) end
end
hook.Add("PostRender","Luma.Outbox",drainAll)
hook.Add("Think","Luma.Outbox",drainAll)
local function deliver(app,json,count)
    local s=app.stats
    s.sent=s.sent+(count or 1)
    s.bytesOut=s.bytesOut+#json
    local frame=FrameNumber()
    if app.outbox then
        if app.outboxBytes+#json>limits.packet then drain(app)
        else
            app.outbox[#app.outbox+1]=json
            app.outboxBytes=app.outboxBytes+#json+1
            return
        end
    end
    if app.sentFrame~=frame then
        app.sentFrame=frame
        return dispatch(app,json)
    end
    app.outbox,app.outboxBytes={json},#json
    pending[#pending+1]=app
end
-- Developer packets. Pages only understand them when they were built in developer mode.
function App:Dev(name,data)
    if not Luma.IsDev() or not self.ready or not self:IsLive() or not IsValid(self.web) then return false end
    local ok,json=pcall(encode,{name="luma:"..name,data=data})
    if ok then deliver(self,json) end
    return ok
end
local function send(app,json,count)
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
-- State is held as one encoded fragment per top-level key, so a patch only pays
-- for the keys it changes. Budgets still cover the complete snapshot.
local stateHead,stateTail='{"name":"state","data":{','}}'
local function fragment(key,value)
    assert(not key:find("\0",1,true),"invalid object key")
    local fields=1
    if istable(value) then fields=4097-validate(value,2,4096)
    else validate(value,2,0) end
    local json=util.TableToJSON({[key]=value})
    assert(json and json:sub(1,1)=="{","expected named state keys")
    return {json=json:sub(2,-2),fields=fields}
end
local function budget(bytes,fields)
    assert(fields+2<=4096,"too many Luma JSON fields")
    assert(bytes+#stateHead+#stateTail<=limits.packet,"Luma packet exceeds 64 KiB")
end
-- Built on the first patch after a full snapshot, then maintained per key.
local function index(app)
    if app.parts then return end
    local parts,bytes,fields={},0,0
    for k,v in pairs(app.values) do
        local part=fragment(k,v)
        parts[k]=part
        bytes,fields=bytes+#part.json+1,fields+part.fields
    end
    app.parts,app.stateBytes,app.stateFields=parts,bytes,fields
end
local function snapshot(app)
    if app.full then return app.full end
    local list={}
    for _,part in pairs(app.parts) do list[#list+1]=part.json end
    return stateHead..table.concat(list,",")..stateTail
end
local function patch(app)
    local set,remove={},{}
    for key in pairs(app.dirty) do
        local part=app.parts[key]
        if part then set[#set+1]=part.json else remove[#remove+1]=key end
    end
    local json='{"name":"luma:patch","data":{"set":{'..table.concat(set,",").."}"
    if #remove>0 then json=json..',"remove":'..util.TableToJSON(remove) end
    json=json.."}}"
    return #json<=limits.packet and json
end
local function flush(self)
    if self.state and self.state~=self.sent then
        deliver(self,self.sent and self.dirty and patch(self) or snapshot(self))
        self.sent,self.stateAt=self.state,SysTime()
    end
    self.dirty=nil
    if #self.queue>0 then
        for _,item in ipairs(self.queue) do deliver(self,item[1],item[2]) end
        self:ClearQueue()
    end
    return self
end
function App:Flush()
    if not (self:IsReady() or self.prepared and self.ready and IsValid(self.web)) then return self end
    return flush(self)
end
-- Chromium paints far less often than the game can render. State written every
-- frame leaves at most once per 8 ms. A lone change still leaves immediately, and
-- an event always carries pending state ahead of it.
local late={}
local function settle(app)
    if SysTime()-(app.stateAt or 0)>=0.008 then return app:Flush() end
    if not app.late then
        app.late=true
        late[#late+1]=app
    end
    return app
end
hook.Add("Think","Luma.State",function()
    if #late==0 then return end
    local now,keep=SysTime(),{}
    for _,app in ipairs(late) do
        if now-(app.stateAt or 0)>=0.008 then app.late=nil app:Flush() else keep[#keep+1]=app end
    end
    late=keep
end)
-- A document written into a warm browser holds these until its listeners exist.
function App:Prime() return flush(self) end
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
    if renderer~="dhtml" then App.Prewarm() end
    local app=setmetatable({id=id,serial=serial,renderer=renderer,options=options,handlers={},queue={},queuedBytes=0,
        parts={},stateBytes=0,stateFields=0,outboxBytes=0,
        interactive=not options.hud,generation=0,values={},stats={renderer=renderer,sent=0,received=0,bytesOut=0,
        bytesIn=0,callsOut=0,callsIn=0,rejected=0,errors=0,opens=0,resumes=0,discards=0,suppressed=0,readyMs=0}},App)
    if options.remember then App.Recall(app) end
    if options.prepare and renderer~="dhtml" then App.QueuePrepare(app) end
    return app
end
function App:Stats() return table.Copy(self.stats) end
function App:IsOpen() return self.visible==true and IsValid(self.host) end
-- A page being prepared can talk to Lua before anyone sees it.
function App:IsLive() return (self.visible==true or self.preparing==true or self.prepared==true) and IsValid(self.host) end
local function connected(app) return app:IsLive() and app.ready==true and IsValid(app.web) end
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
    local delta,remove,total,changed={},{},0,0
    for k,v in pairs(data) do
        assert(isstring(k),"expected named state keys")
        total=total+1
        if not equal(self.values[k],v) then delta[k],changed=v,changed+1 end
    end
    for k in pairs(self.values) do
        if data[k]==nil then remove[#remove+1],changed=k,changed+1 end
    end
    if self.state and changed==0 then
        self.stats.suppressed=self.stats.suppressed+1
        return self:Flush()
    end
    -- Send only what differs, unless most of the snapshot changed.
    if self.state and changed*2<=total then return self:Patch(delta,remove) end
    self.full=encode({name="state",data=data})
    self.state,self.values,self.parts={},table.Copy(data),nil
    self.dirty,self.sent=nil,nil
    return settle(self)
end
function App:GetState() return table.Copy(self.values) end
function App:Patch(delta,remove,defer)
    assert(not self.dead and istable(delta),"expected a state patch")
    index(self)
    local changed,bytes,fields={},self.stateBytes,self.stateFields
    local function change(k,part)
        local old=changed[k]
        if old==nil then old=self.parts[k] end
        if old then bytes,fields=bytes-#old.json-1,fields-old.fields end
        if part then bytes,fields=bytes+#part.json+1,fields+part.fields end
        changed[k]=part
    end
    for k,v in pairs(delta) do
        assert(isstring(k),"expected named state keys")
        change(k,fragment(k,v))
    end
    if remove then
        assert(istable(remove) and table.IsSequential(remove),"expected a key list")
        for _,k in ipairs(remove) do
            assert(isstring(k),"invalid removal key")
            change(k,false)
        end
    end
    budget(bytes-1,fields)
    local differs=not self.state
    for k,part in pairs(changed) do
        local value
        if part then value=delta[k] end
        if not equal(self.values[k],value) then differs=true break end
    end
    if differs then
        self.dirty=self.dirty or {}
        for k,part in pairs(changed) do
            local value
            if part then value=delta[k] end
            if istable(value) then value=table.Copy(value) end
            self.values[k],self.parts[k],self.dirty[k]=value,part or nil,true
        end
        self.state,self.stateBytes,self.stateFields,self.full={},bytes,fields,nil
    else self.stats.suppressed=self.stats.suppressed+1 end
    if not defer then return settle(self) end
    if self:IsReady() and not self.scheduled then
        self.scheduled=true
        timer.Simple(0,function() self.scheduled=nil self:Flush() end)
    end
    return self
end
function App:Schedule(delta,remove) return self:Patch(delta,remove,true) end
function App:Emit(name,data)
    assert(not self.dead and outbound(name),"invalid or reserved event")
    -- Valid names need no escaping, so only the payload is walked and encoded.
    if not istable(data) then return send(self,encode({name=name,data=data}),1) end
    validate(data,1,4094)
    local json=util.TableToJSON(data)
    assert(json and #json+#name+20<=limits.packet,"Luma packet exceeds 64 KiB")
    return send(self,'{"name":"'..name..'","data":'..json.."}",1)
end
function App:Batch(events)
    assert(not self.dead and istable(events) and #events>=1 and #events<=limits.batch
        and table.IsSequential(events),"expected 1-64 events")
    local clean={}
    for i,v in ipairs(events) do
        assert(istable(v) and outbound(v.name),"invalid batch event")
        clean[i]={name=v.name,data=v.data}
    end
    return send(self,encode({name="luma:batch",data=clean}),#clean)
end

local function invoke(app,name,data,id)
    local fn=app.handlers[name]
    local web=app.web
    local result,err
    app.stats.received=app.stats.received+1
    if not fn then
        app.stats.rejected=app.stats.rejected+1
        err="Unknown event"
        if Luma.IsDev() then hook.Run("LumaUnhandled",app,name,data) end
    else
        local ok,value=pcall(fn,data,app)
        if ok then result=value
        else
            app.stats.errors=app.stats.errors+1
            if not Luma.IsDev() then Luma.Print("error",app.id,"app:On(\""..name.."\")",value) end
            err="Handler failed"
            if Luma.IsDev() then hook.Run("LumaHandlerError",app,name,tostring(value)) end
        end
    end
    if id>0 and app.web==web and connected(app) then
        local ok,json=pcall(encode,{id=id,data=result,error=err})
        if not ok then app.stats.errors=app.stats.errors+1 end
        -- State the handler changed must arrive before its reply.
        if app.state~=app.sent then flush(app) end
        deliver(app,ok and json or encode({id=id,error="Invalid response"}))
    end
end
local accept
function App:Receive(raw)
    local s=self.stats
    local function reject() s.rejected=s.rejected+1 end
    s.callsIn=s.callsIn+1
    if not self:IsLive() or not isstring(raw) or #raw>limits.packet then return reject() end
    s.bytesIn=s.bytesIn+#raw
    local msg=util.JSONToTable(raw,false,true)
    if raw:byte(1)~=91 then return accept(self,msg,reject) end
    -- Packets emitted within one browser task arrive as one array, in order.
    if not istable(msg) or #msg<1 or #msg>limits.batch or not table.IsSequential(msg) then return reject() end
    local gen=self.generation
    for _,item in ipairs(msg) do
        if gen~=self.generation or not self:IsLive() then return end
        accept(self,item,reject)
    end
end
accept=function(self,msg,reject)
    local s=self.stats
    if not istable(msg) or not isstring(msg.name) then return reject() end
    local name,id=msg.name,msg.id
    if name=="luma:ready" then
        if self.ready then return reject() end
        self.ready=true
        s.opens=s.opens+1
        s.readyMs=(SysTime()-self.started)*1000
        timer.Remove("Luma.Ready."..self.serial)
        if self.preparing then
            flush(self)
            App.Settle(self)
            return
        end
        self:Flush()
        hook.Run("LumaOpened",self)
        return
    end
    if name=="luma:error" and Luma.IsDev() then hook.Run("LumaPageError",self,msg.data) return end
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
            if gen~=self.generation or not connected(self) then break end
            invoke(self,v.name,v.data,0)
        end
        return
    end
    if not eventName(name) or not isnumber(id) or id<0 or id>2147483647 or id%1~=0 then return reject() end
    invoke(self,name,msg.data,id)
end
