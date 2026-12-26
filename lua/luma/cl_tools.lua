-- Developer utilities. No recurring profiler work while the inspector is closed.
local frame
local history={}
local function record(app,event)
    if #history>=64 then table.remove(history,1) end
    history[#history+1]=("%s  #%d  %s  %s"):format(os.date("%H:%M:%S"),app.serial,app.id,event)
end
hook.Add("LumaOpened","Luma.Log",function(app) record(app,("ready in %.1f ms"):format(app.stats.readyMs)) end)
hook.Add("LumaError","Luma.Log",function(app,why) record(app,"failed / "..why) end)
hook.Add("LumaClosed","Luma.Log",function(app) record(app,"closed") end)
hook.Add("LumaResumed","Luma.Log",function(app) record(app,"resumed") end)

local function snapshot()
    local report={version=Luma.Version,assets=Luma.Assets(),history=table.Copy(history),windows={}}
    for _,app in ipairs(Luma.Windows()) do
        local s=app:Stats()
        s.id,s.serial,s.queue=app.id,app.serial,#app.queue
        s.status=not app:IsOpen() and "hidden" or not app:IsReady() and "loading" or app.interactive and "window" or "HUD"
        report.windows[#report.windows+1]=s
    end
    return report
end
function Luma.Profile() return snapshot() end
concommand.Add("luma_profile",function()
    local data=snapshot()
    print("[Luma] "..util.TableToJSON(data,true))
    file.CreateDir("luma")
    file.Write("luma/profile.json",util.TableToJSON(data,true))
end)
concommand.Add("luma_reload",function(_,_,args)
    for _,app in ipairs(Luma.Windows()) do if app.id==args[1] then app:Reload() end end
end)
concommand.Add("luma_inspect",function()
    if IsValid(frame) then frame:Remove() return end
    frame=vgui.Create("DFrame")
    frame:SetTitle("Luma "..Luma.Version.."   /   Inspector")
    frame:SetSize(math.min(910,ScrW()),math.min(510,ScrH()))
    frame:Center()
    frame:MakePopup()
    local list=vgui.Create("DListView",frame)
    list:Dock(TOP)
    list:SetTall(170)
    for _,label in ipairs({"View","Status","Ready ms","Events out/in","Calls out/in","KiB out/in","Queue","Reject / Err"}) do
        local col=list:AddColumn(label)
        if label=="View" then col:SetMinWidth(170) end
    end
    local export=vgui.Create("DButton",frame)
    export:Dock(BOTTOM)
    export:SetText("Save profile to data/luma/profile.json")
    export.DoClick=function() RunConsoleCommand("luma_profile") end
    local log=vgui.Create("DTextEntry",frame)
    log:Dock(BOTTOM)
    log:SetTall(108)
    log:SetMultiline(true)
    log:SetEditable(false)
    local assets=vgui.Create("DListView",frame)
    assets:Dock(FILL)
    for _,label in ipairs({"Package","Source","Packed","Resident","Hash"}) do assets:AddColumn(label) end
    local nextUpdate=0
    local previous
    local think=frame.Think
    frame.Think=function(self)
        think(self)
        if RealTime()<nextUpdate then return end
        nextUpdate=RealTime()+0.5
        local data=snapshot()
        local json=util.TableToJSON(data)
        if previous==json then return end
        previous=json
        list:Clear()
        assets:Clear()
        for _,s in ipairs(data.windows) do
            list:AddLine("#"..s.serial.." "..s.id,s.status,("%.1f"):format(s.readyMs),s.sent.."/"..s.received,
                s.callsOut.."/"..s.callsIn,("%.1f/%.1f"):format(s.bytesOut/1024,s.bytesIn/1024),s.queue,s.rejected.."/"..s.errors)
        end
        for id,p in SortedPairs(data.assets) do
            assets:AddLine(id,p.source,(p.progress and p.progress.."/" or "")..p.bytes,p.resident and "yes" or "no",p.hash:sub(1,12))
        end
        log:SetText(table.concat(data.history,"\n",math.max(1,#data.history-5)))
    end
end)
