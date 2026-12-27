# Getting started

You need a Garry's Mod server you can restart and the `luma` folder in its `garrysmod/addons`. Nothing else: no npm, no build step, no web host.

## 1. Create a page

Turn on developer mode in the **server console**, then create a project:

```
luma_dev 1
luma_new my_shop menu
```

The templates are `counter` (the smallest useful window), `menu` (a list with buttons) and `hud` (a display with no input).

## 2. Edit it in the game

Join as a superadmin and run this in the **client console**:

```
luma_edit my_shop
```

Press **Preview** to open the page beside the editor. Change something in `style.css` and press **Ctrl+S**. The page updates without reloading.

The preview uses the made-up values in `preview.json`, so you can design a page before writing any Lua. When you click a button in the preview, the event it would send to Lua appears under **Events**.

If you prefer your own editor, skip this step. See [use your own editor](#use-your-own-editor).

## 3. Turn it into an addon

GMod cannot write into the addons folder, so a small script does it. In PowerShell, from `garrysmod/addons/luma/tools`:

```powershell
.\luma.ps1 export my_shop
```

This creates `addons/my_shop` with your web files and a working Lua file. Restart the server, join, and run `my_shop` in the client console.

If Windows says scripts are disabled, you can allow this one script for one run with `powershell -ExecutionPolicy Bypass -File luma.ps1 export my_shop`. On another system, copy the files from `garrysmod/data/luma/dev/web/my_shop` without their `.txt` ending, and take the Lua from **Lua code to copy** in the editor.

## 4. Connect it to Lua

The generated file has two halves. The server half lists the files to send. The client half opens the window and handles its events:

```lua
local app = Luma.Create("my_shop", {width=460, height=340, draggable=true, retain=60})
app:SetState({title="Shop", money="$1,250", items={{id=1, name="Medkit", price=150}}})

app:On("buy", function(data)
    -- data.id came from the page
end)

concommand.Add("my_shop", function() app:Toggle() end)
```

| You want to | Write |
| --- | --- |
| Show a value | `app:SetState({money="$500"})` in Lua, `data-luma-text="money"` in HTML |
| Change one value | `app:Patch({money="$400"})` |
| Run Lua on a click | `data-luma-click="buy"` in HTML, `app:On("buy", function(data) end)` in Lua |
| Send an event to the page | `app:Emit("sold", {id=1})` in Lua, `Luma.on("sold", data => {})` in JavaScript |
| Ask Lua for an answer | `const price = await Luma.request("price", {id: 1})`, and return a value from `app:On("price", ...)` |

## 5. Keep gameplay on the server

`app:On` runs on the **client**, and players can change what their client sends. Never give items or money there. Send your own net message and check everything again on the server:

```lua
-- client
app:On("buy", function(data)
    net.Start("my_shop.buy")
    net.WriteUInt(data.id, 8)
    net.SendToServer()
end)

-- server
util.AddNetworkString("my_shop.buy")
net.Receive("my_shop.buy", function(_, ply)
    local item = ITEMS[net.ReadUInt(8)]
    if not item or not ply:canAfford(item.price) then return end
    ply:addMoney(-item.price)
    ply:Give(item.class)
end)
```

`canAfford` and `addMoney` are DarkRP functions. Use your gamemode's own.

## Use your own editor

Create the addon directly, with no draft:

```powershell
.\luma.ps1 new my_shop -Template menu
```

Restart the server and set `luma_dev 1`. Luma checks your files once a second. Saving CSS updates open windows in place. Saving HTML or JavaScript reloads the page and keeps your Lua state.

## When something goes wrong

| What you see | What to do |
| --- | --- |
| A red bar at the bottom of the page | It names the file and line. `luma_problems` prints the list again |
| `luma_edit` says to set `luma_dev 1` | Set it in the **server** console. It resets on every map change, so add it to `server.cfg` on a development server |
| Nothing opens at all | Run `luma_stats` on the client. If your app is missing, the server console says why it did not build |
| "Blocked by Luma's page policy" | The page tried to load a remote or linked file. List it in `Luma.Register` instead |
| A new addon is not found | Restart the server. GMod only finds new addon folders at startup |
| Saved Lua changes do nothing | Reload the map. Live updates cover web files only |

Next: [components and bindings](components.md), [developer tools](developer-tools.md), [performance](performance.md), [full reference](reference.md).
