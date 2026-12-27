-- Luma | Standalone client UI framework
Luma = Luma or {}
Luma.Version = "0.7.0-alpha.1"
Luma.Limits = {apps=66, packed=1024*1024, html=4*1024*1024, chunk=16384, packet=65536, batch=64}
function Luma.ValidID(id)
    return isstring(id) and #id<=48 and id:match("^[a-z][a-z0-9_.-]*$") ~= nil
end

-- Set on the server only. Clients read the replicated value.
local dev=CreateConVar("luma_dev","0",{FCVAR_REPLICATED},"Luma developer mode. Use on development servers only",0,1)
function Luma.IsDev() return dev:GetBool() end

include("luma/sh_log.lua")
local modules={"luma/cl_assets.lua","luma/cl_bridge.lua","luma/cl_shared.lua","luma/cl_window.lua","luma/cl_tools.lua","luma/cl_dev.lua","luma/cl_editor.lua"}
if SERVER then
    AddCSLuaFile()
    AddCSLuaFile("luma/sh_log.lua")
    for _,path in ipairs(modules) do AddCSLuaFile(path) end
    include("luma/sv_assets.lua")
    include("luma/sv_dev.lua")
    Luma.Register("luma_desktop",{root="web/luma",entry="desktop.html",scripts={"desktop.js"}})
    Luma.Library("luma.bind",{root="web/luma/ui",scripts={"bind.js"}})
    Luma.Library("luma.ui",{root="web/luma/ui",requires={"luma.bind"},styles={"ui.css"},scripts={"ui.js"}})
else
    for _,path in ipairs(modules) do include(path) end
end
hook.Run("LumaReady",Luma)
Luma.Print("good",Luma.Version.." ready")
