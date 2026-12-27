-- One look for everything Luma prints. Luma.Print writes to the console, Luma.Chat to a player's chat.
local colors={
    tag=Color(76,155,232), text=Color(222,228,238), dim=Color(140,152,172),
    info=Color(76,155,232), good=Color(87,199,133), warn=Color(232,182,76), error=Color(239,107,107)
}
local labels={warn="warning  ",error="error  "}
Luma.Colors=colors
-- Luma.Print("error","my_shop","web/my_shop/app.js:3","x is not defined")
-- Only the last value is the message. Values before it are shown as its source.
function Luma.Print(kind,...)
    local color=colors[kind] or colors.info
    local list,count={...},select("#",...)
    local out={colors.tag,"[Luma] "}
    if labels[kind] then out[#out+1]=color out[#out+1]=labels[kind] end
    for i=1,count-1 do
        out[#out+1]=i==1 and colors.text or colors.dim
        out[#out+1]=tostring(list[i]).."  "
    end
    out[#out+1]=(kind=="info" or not colors[kind]) and colors.text or color
    out[#out+1]=tostring(list[count]).."\n"
    MsgC(unpack(out))
end

local kinds={"info","good","warn","error"}
local index={}
for i,name in ipairs(kinds) do index[name]=i end
local function trim(text)
    -- Cut on a character boundary, so a long message stays valid UTF-8.
    text=tostring(text):gsub("[%c]"," ")
    if #text<=400 then return text end
    local stop=400
    while stop>0 and text:byte(stop+1)>=0x80 and text:byte(stop+1)<0xC0 do stop=stop-1 end
    return text:sub(1,stop).."..."
end
if SERVER then
    util.AddNetworkString("luma1.chat")
    -- target: a player, a list of players, or nil for everyone.
    function Luma.Chat(target,kind,text)
        assert(index[kind],"expected info, good, warn or error")
        if IsEntity(target) and not IsValid(target) then return Luma.Print(kind,text) end
        net.Start("luma1.chat")
        net.WriteUInt(index[kind],3)
        net.WriteString(trim(text))
        if target==nil then net.Broadcast() else net.Send(target) end
    end
    -- Answers a command where it was typed: a player's chat, or the server console.
    function Luma.Reply(ply,kind,text)
        if IsValid(ply) then Luma.Chat(ply,kind,text) else Luma.Print(kind,text) end
    end
else
    local function show(kind,text)
        chat.AddText(colors.tag,"[Luma] ",kind=="info" and colors.text or colors[kind],text)
    end
    -- The first argument exists on the server only. On the client: Luma.Chat("good","Saved")
    function Luma.Chat(kind,text)
        assert(index[kind],"expected info, good, warn or error")
        show(kind,trim(text))
    end
    net.Receive("luma1.chat",function()
        local kind=kinds[net.ReadUInt(3)]
        local text=net.ReadString()
        if kind then show(kind,trim(text)) end
    end)
end
