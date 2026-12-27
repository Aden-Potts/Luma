# Luma 0.7.0-alpha.1

Build Garry's Mod interfaces with HTML, CSS and JavaScript. Your server sends the files to players. There is no npm, build step, web host or client download to install.

## Try it in five minutes

1. Put the `luma` folder in your server's `garrysmod/addons` and restart the server.
2. In the **server console**: `luma_dev 1`, then `luma_new my_shop menu`
3. Join as a superadmin. In the **client console**: `luma_edit my_shop`
4. Press **Preview**, change `style.css`, and press **Ctrl+S**. The page updates in front of you.

[Getting started](docs/getting-started.md) continues from there to a finished addon.

## What it looks like

```html
<main class="lu-window">
  <output class="lu-big" data-luma-text="count"></output>
  <button class="lu-button lu-primary" data-luma-click="add">Add one</button>
</main>
```

```lua
local app = Luma.Create("counter", {width=300, height=190})
app:SetState({count=0})
app:On("add", function() app:Patch({count=app:GetState().count + 1}) end)
concommand.Add("counter", function() app:Toggle() end)
```

That is a complete window. The server registers its files with [`Luma.Register`](docs/reference.md#registering-an-app).

## What you get

- **An in-game editor** with live preview, highlighting and a problems list.
- **Errors that name your file and line**, in the page, the console and the editor.
- **Live updates.** CSS changes apply without a reload. Other changes reload the page and keep your Lua state.
- **Ready-made components**, and HTML attributes that connect text, lists and buttons to Lua without JavaScript.
- **Project templates** and a tool that turns a draft into an addon.
- **Fast windows.** See [performance](docs/performance.md) for measurements and advice.

## Documentation

| Guide | Contents |
| --- | --- |
| [Getting started](docs/getting-started.md) | From nothing to a working addon, and fixes for common problems |
| [Components and bindings](docs/components.md) | Buttons, lists, tabs, forms, images and icons |
| [Developer tools](docs/developer-tools.md) | The editor, errors, live updates and security |
| [Performance](docs/performance.md) | What to expect, and how to keep it fast |
| [API reference](docs/reference.md) | Every function, option, command and limit |

## Good to know

- This is an alpha. Functions can still change between versions. Update the server and reload the map together.
- Players need a GMod client with Chromium. Older browsers without it are not supported.
- Events from a page reach **client** Lua. Check anything that affects gameplay again on the server.
- Leave `luma_dev` off on public servers.
- The optional `luma_example` addon has larger examples.
