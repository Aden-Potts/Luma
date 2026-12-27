-- The in-game editor's client half. It is a normal Luma window. Every file
-- operation is a request that the server checks again.
local app
-- Typed commands answer in both places, because either one may be out of sight.
local function say(text) Luma.Print("warn",text) Luma.Chat("warn",text) end
local calls,serial={},0
local uploads={}
local function send(q)
    local bytes=util.Compress(util.TableToJSON(q))
    if #bytes>60000 then return false end
    net.Start("luma1.dev")
    net.WriteData(bytes,#bytes)
    net.SendToServer()
    return true
end
-- Luma.DevRequest("list",{},function(data,error) end)
function Luma.DevRequest(op,args,callback)
    serial=serial+1
    local id=serial
    local q=table.Copy(args or {})
    q.id,q.op=id,op
    calls[id]=callback or function() end
    if not send(q) then calls[id]=nil return callback(nil,"the file is too large to send") end
    timer.Simple(12,function()
        local fn=calls[id]
        if not fn then return end
        calls[id]=nil
        fn(nil,"the server did not answer. Developer mode needs luma_dev 1 and superadmin")
    end)
end
net.Receive("luma1.dev",function(bits)
    local json=util.Decompress(net.ReadData(bits/8),1024*1024)
    local data=json and util.JSONToTable(json,false,true)
    if not istable(data) or not calls[data.id] then return end
    local fn=calls[data.id]
    calls[data.id]=nil
    fn(data.data,data.error)
end)

-- Split on UTF-8 boundaries. Each part stays well inside one 64 KiB packet once escaped.
local function parts(text)
    local out,at={},1
    while at<=#text do
        local stop=math.min(#text,at+9999)
        while stop<#text and stop>at do
            local b=text:byte(stop+1)
            if b<0x80 or b>=0xC0 then break end
            stop=stop-1
        end
        out[#out+1]=text:sub(at,stop)
        at=stop+1
    end
    return out
end
local function run(view,id,op,args)
    -- A reloaded page starts its request numbers again, so late replies must not reach it.
    local generation=view.generation
    Luma.DevRequest(op,args,function(data,err)
        if view~=app or not view:IsReady() or view.generation~=generation then return end
        if err then view:Emit("reply",{id=id,error=err}) return end
        local text=data.text
        data.text=nil
        local ok,why=pcall(function()
            for _,part in ipairs(isstring(text) and parts(text) or {}) do view:Emit("reply",{id=id,part=part}) end
            view:Emit("reply",{id=id,data=data})
        end)
        if not ok then view:Emit("reply",{id=id,error="this file cannot be shown: "..tostring(why):gsub("^.-%.lua:%d+: ","")}) end
    end)
end
local queued
local function problems()
    if queued or not app or not app:IsOpen() then return end
    queued=true
    timer.Simple(0.05,function()
        queued=nil
        if not app or not app:IsReady() then return end
        local list={}
        local all=Luma.Problems()
        for i=#all,math.max(1,#all-39),-1 do
            local p=all[i]
            list[#list+1]={app=p.app,kind=p.kind,file=p.file,line=p.line,count=p.count,message=p.message:sub(1,500)}
        end
        pcall(app.Emit,app,"problems",list)
    end)
end
hook.Add("LumaProblem","Luma.Editor",problems)
hook.Add("LumaPreviewEvent","Luma.Editor",function(view,name,data)
    if not app or not app:IsReady() then return end
    local text=istable(data) and util.TableToJSON(data) or tostring(data)
    pcall(app.Emit,app,"event",{app=view.id,name=name,data=text:sub(1,400)})
end)
local function create()
    app=Luma.Create("luma_editor",{width=math.min(1100,ScrW()),height=math.min(720,ScrH()),minWidth=640,minHeight=400,
        draggable=true,resizable=true,retain=true})
    app:On("begin",function(q)
        if not istable(q) or not isnumber(q.id) or not isstring(q.op) or not isnumber(q.parts) or q.parts<0 or q.parts>64 then return end
        local args=istable(q.args) and q.args or {}
        if q.parts==0 then return run(app,q.id,q.op,args) end
        for id,up in pairs(uploads) do if up.generation~=app.generation then uploads[id]=nil end end
        if table.Count(uploads)>=8 then return end
        uploads[q.id]={generation=app.generation,op=q.op,args=args,left=q.parts,parts={}}
    end)
    app:On("part",function(q)
        local up=istable(q) and uploads[q.id]
        if not up or up.generation~=app.generation or not isstring(q.part) then return end
        up.parts[#up.parts+1]=q.part
        up.left=up.left-1
        if up.left>0 then return end
        uploads[q.id]=nil
        up.args.text=table.concat(up.parts)
        run(app,q.id,up.op,up.args)
    end)
    app:On("preview",function(q)
        local view,err=Luma.Preview(istable(q) and q.project or "",util.JSONToTable(istable(q) and isstring(q.config) and q.config or "",false,true))
        if not view then return {error=err} end
        return {}
    end)
    app:On("forget",function(q) if istable(q) and isstring(q.project) then Luma.ClearProblems(q.project) end end)
    app:On("clear",function() Luma.ClearProblems() end)
end
function Luma.OpenEditor(project)
    if not Luma.IsDev() then say("Set luma_dev 1 in the server console to use the editor.") return end
    if not LocalPlayer():IsSuperAdmin() then say("The editor is for superadmins.") return end
    if not Luma.AssetInfo("luma_editor") then say("The editor is still loading. Try again in a moment.") return end
    if not app or app.dead then create() end
    app:Open()
    app:Emit("goto",{project=project})
    problems()
    return app
end
concommand.Add("luma_edit",function(_,_,args) Luma.OpenEditor(args[1]) end,nil,"Open the Luma editor: luma_edit [project]")
concommand.Add("luma_preview",function(_,_,args)
    local id=args[1] or ""
    Luma.DevRequest("read",{project=id,file="preview.json"},function(data,err)
        local view,why
        if data then view,why=Luma.Preview(id,util.JSONToTable(data.text or "",false,true)) end
        if not view then say(err or why) end
    end)
end,nil,"Open a page with its preview.json state: luma_preview <project>")
hook.Add("LumaDevMode","Luma.Editor",function(on)
    if on then return end
    if app then app:Destroy() app=nil end
    calls,uploads={},{}
end)
