-- Luma | Standalone client UI framework
Luma = Luma or {}
Luma.Version = "0.5.1-alpha.1"
Luma.Limits = {apps=65, packed=1024*1024, html=4*1024*1024, chunk=16384, packet=65536, batch=64}
function Luma.ValidID(id)
    return isstring(id) and #id<=48 and id:match("^[a-z][a-z0-9_.-]*$") ~= nil
end

local modules={"luma/cl_assets.lua","luma/cl_bridge.lua","luma/cl_shared.lua","luma/cl_window.lua","luma/cl_tools.lua"}
if SERVER then
    AddCSLuaFile()
    for _,path in ipairs(modules) do AddCSLuaFile(path) end
    include("luma/sv_assets.lua")
    Luma.Register("luma_desktop",{root="web/luma",entry="desktop.html",scripts={"desktop.js"}})
else
    for _,path in ipairs(modules) do include(path) end
end
hook.Run("LumaReady",Luma)
print("[Luma] "..Luma.Version.." ready")
