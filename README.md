# Luma 0.2.0-alpha.1

Build a Garry's Mod UI with separate HTML, CSS and JavaScript files. The server packages registered assets in memory. No npm, build tool or web host is required.

## Install and try it

Extract `luma` and optionally `luma_example` directly into the server's `garrysmod/addons` folder. Restart the server process to mount new addon folders, then join with a Chromium-enabled GMod client. The optional third folder, `luma_lab`, adds tests and benchmarks. None of the examples or tests is required by the framework. This alpha is for a manual server install. No Workshop package or TypeScript toolchain is included.

| Command | Where | Effect |
| --- | --- | --- |
| `luma_example` | Client | Toggle the preloaded vanilla counter |
| `luma_jquery` | Client | Toggle the lazy-loaded jQuery counter |
| `luma_demo` | Client | Search 5,000 generated parts, simulate an order, resize the window or pin the HUD |
| `luma_hud` | Client | Toggle the input-transparent order summary |
| `luma_inspect` | Client | Toggle the native window and package inspector |
| `luma_profile` | Client | Print and write a snapshot to `data/luma/profile.json` |
| `luma_reload my_counter` | Client | Remount matching open windows from current assets |
| `luma_stats` | Client | Inspect packed sizes, sources and hash prefixes |
| `luma_cache 0` | Client | Skip future disk reads and writes. Set to 1 to re-enable |
| `luma_memory_mib 12` | Client | Limit unpacked document cache to 4–64 MiB, enforced on insert |
| `luma_cache_clear` | Client | Remove Luma hash cache entries and release cached documents |
| `luma_watch 1` | Server | Watch web file size and modification time once a second. Off by default |
| `luma_packages` | Server console | Print file counts, raw and packed bytes and hash prefixes |
| `luma_budget_kib 128` | Server | Share 16–1024 KiB of package payload per 100 ms across downloads |
| `luma_refresh` | Server console | Rebuild registered web assets. Changed windows reopen with their latest Lua state |
| `luma_chunk_kib 16` | Server | Set the per-client chunk size from 1 to 16 KiB per 100 ms |

Click **+ 1** twice, subtract one, then reset. Both examples should show **Reset from 1**. The title bar is draggable. Close with **x** or Escape. Reconnect and repeat. Unchanged cached packages should show `disk` after the app loads. The source describes the initial load for this session.

## Make an app

Create an addon with a shared autorun script at `lua/autorun/my_counter.lua`. Use a unique directory such as `web/my_counter` for your web files. Paths are relative to GMod's mounted filesystem. Use lowercase filenames.

```lua
if SERVER then
    AddCSLuaFile()
    Luma.Register("my_counter", {
        root = "web/my_counter",
        entry = "index.html",
        scripts = {"app.js"},
        preload = false,
        cache = true
    })
    return
end

local app = Luma.Create("my_counter", {width=300, height=140})
local count = 0
app:On("add", function()
    count = count + 1
    app:SetState({count=count})
end)
concommand.Add("my_counter", function()
    app:SetState({count=count}):Open()
end)
```

The `00_luma.lua` autorun should run first. For arbitrary load order, use the `LumaReady` hook when the global is absent, as in the example addon.

Save this fragment as `web/my_counter/index.html`. A full document with an explicit head and body also works.

```html
<button id="add">Add one</button>
<output id="count"></output>
<button id="close">Close</button>
```

Save this script as `web/my_counter/app.js`.

```js
Luma.on("state", state => {
  document.getElementById("count").textContent = state.count;
});
document.getElementById("add").onclick = () => Luma.emit("add");
document.getElementById("close").onclick = () => Luma.close();
```

Add `styles = {"style.css"}` to the registration to include a stylesheet. Set `jquery = true` to use the client's built-in jQuery before your scripts load. Other local, browser-compatible classic scripts can be listed in dependency order, for example `scripts = {"vendor/library.js", "app.js"}`. Include the applicable library licenses. This loader does not resolve imports or fetch linked resources. Use self-contained scripts and data URLs for images and fonts. Remote dependencies and dynamic evaluation are disabled by the document policy.

## Share local libraries

Declare libraries before registering their consumers. Paths are relative to each library's own mounted `web/` folder. Dependencies load once per document, before the app, in depth-first order. Cycles and missing dependencies fail during registration. There is no cross-document script shared memory. The client supplies its own built-in jQuery when requested.

```lua
Luma.Library("vendor.widgets", {
    root="web/vendor_widgets", requires={"jquery"},
    styles={"widgets.css"}, scripts={"widgets.js"}
})
Luma.Register("store", {
    root="web/store", requires={"vendor.widgets"}, scripts={"store.js"}
})
```

Call `Luma.Register` again with the same ID and root to replace an app definition. Use `Luma.Unregister(id)` to remove it. Use `luma_refresh` after changing a registered library definition. A failed rebuild keeps the prior working package. A syntactically valid package can still contain JavaScript bugs, so check the client console.

## Bridge and lifecycle

- `Luma.Create(id, options)` returns an independent window. Options include `width`, `height`, `draggable` and `retain`. Put `data-luma-drag` on a drag handle.
- `app:Open()` requests missing assets and opens a DHTML view. `app:Close()` removes the panel by default. Set `retain=true` to hide a ready view instead. Hidden documents may retain browser resources. `app:Destroy()` releases the view and handlers permanently.
- `app:IsOpen()` and `app:IsReady()` distinguish visibility from bridge readiness. Client hooks include `LumaOpened(app)` on a fresh handshake, `LumaClosed(app)` and `LumaError(app, reason)`.
- `app:SetState(table)` replaces the latest snapshot. It suppresses identical encoded states and sends the latest one when ready. `app:Emit(name, data)` sends a separate event. JavaScript `Luma.on(name, fn)` returns an unsubscribe function.
- JavaScript `Luma.emit(name, data)` calls the client Lua handler registered with `app:On(name, function(data, app) ... end)`. Use `app:Off(name)` to unregister it. `await Luma.request(name, data)` resolves with that handler's synchronous return value or rejects on errors or timeout. Requests expire after ten seconds. Use JSON-safe values. Keep payloads below 64 KiB and queues under 64 messages. Event names starting with `luma:` are reserved.
- This bridge ends at client Lua. For gameplay changes, send a separate game network request and validate permissions, inputs and ownership on the server. Keep secrets and player-specific data out of downloadable assets. Render player text with `textContent` or jQuery `.text()`.

## Delivery

The server sends a manifest with app IDs, hashes, sizes and flags. The client checks its local cache and requests missing compressed bytes by registered ID and hash. It checks the content hash before decompressing. Files are saved under `garrysmod/data/luma/v1` on the client. A write failure falls back to memory. Set `cache=false` on an app to skip disk caching. Disabling caching does not erase older files.

This alpha allows 64 registered apps, 4 MiB of assembled HTML per app and 1 MiB of compressed data per app. It warns above 256 KiB compressed. The client prunes its own hash-named disk cache to 32 MiB after writes. The document cache evicts the least recently used entry above its memory limit. Active Chromium views and the JS heap are separate allocations. A hash detects corrupted or changed data. Only install web code you trust.

Use `luma_refresh` after changing registered web files. Restart after adding new addon folders or changing the framework's Lua files. The example shares one HTML template and stylesheet between two separate apps. Check `luma_example/web/luma_example/app.js` and `jquery.js` to compare the two implementations.

## Window options

| Option or method | Behavior |
| --- | --- |
| `width`, `height`, `minWidth`, `minHeight`, `x`, `y` | Starts centered by default. Coordinates are screen pixels. Sizes and positions are clamped to the screen |
| `draggable=true`, `resizable=true` | Put `data-luma-drag` on a title bar and `data-luma-resize` on a bottom-right grip |
| `hud=true` | Opens without a popup, mouse capture or keyboard focus |
| `app:SetInteractive(bool)`, `app:Focus()` | Enable or disable input, or focus a visible interactive window |
| `app:Resize(w,h)`, `app:SetPos(x,y)`, `app:Center()` | Change bounds. Position and size survive remounts |
| `app:Reload()` | Rebuild the view, preserving client Lua state and handlers. JS variables, selection and scroll reset |
| `app:Stats()`, `Luma.Windows()`, `Luma.Profile()` | Get counters, a list of live or retained instances, or an inspector snapshot |

Fresh handshakes fire `LumaOpened` after state and queued messages have been submitted. The browser's `ready` event signals connection and can precede the initial state. Subscribe before the handshake. `LumaResumed` fires when a retained hidden view is shown. Hidden views ignore incoming messages and may still run JS timers. Destroy views when finished. Escape requests close unless the page handles the key first.

## State and throughput

```lua
app:SetState({balance=500, items=0, hint="Choose a part"})
app:Patch({balance=400, items=1}, {"hint"})
app:Schedule({balance=300})
app:Schedule({items=2})
-- Coalesces pending state into a single delivery before the next event.
app:Batch({
    {name="receipt", data={id=10}},
    {name="sound", data={cue="accepted"}}
})
```

```js
const stop = Luma.watch("balance", (value, previous) => {
  document.getElementById("balance").textContent = String(value);
});
Luma.batch([{name:"select", data:10}, {name:"confirm"}]);
// Call stop() when removing the component.
```

- State is an object with string keys. `Patch` replaces top-level keys, then deletes keys listed in its second argument. Each update validates the full snapshot. `Schedule` reduces bridge deliveries and still does Lua validation and serialization per call. `Flush()` forces pending delivery when ready. `GetState()` returns a Lua copy. JS `getState()` returns a shallow-frozen snapshot. Treat nested values as read-only.
- A patch publishes the reconstructed `state` followed by `patch` with `set` and optional `remove`. A remount receives a fresh full snapshot. `watch` reports an existing value immediately and subsequent changes by JS identity. Use primitive keys for stable comparisons.
- Use 1–64 events per batch. A batch uses one call and preserves order. It has no per-item replies or rollback. A handler that closes the app can prevent the remaining events from running.
- Use JSON-safe strings, finite numbers, booleans, named objects and dense arrays. Avoid embedded NULs, mixed keys, nulls, sparse arrays and cyclic data. Lua cannot distinguish every empty array from an empty object. Lua packets allow up to 4,096 fields and 24 container levels. Keep JS structures similarly small for the engine decoder.
- Event names match `[A-Za-z][A-Za-z0-9_:.-]{0,63}`. The prefix `luma:` is internal. Lua-to-browser events also reserve `state`, `ready` and `patch`. Each encoded envelope is limited to 65,536 UTF-8 bytes including metadata. There are 64 pending JS requests, 64 pre-connect JS packets, and 64 pre-ready Lua packets totaling at most 256 KiB. Closing discards queued events.
- For large lists, wait for `LumaOpened`, send bounded pages, and keep scrolling local. A single giant snapshot will hit limits. See `luma_lab/lua/luma_lab/list.lua` for explicit chunking. For dynamic content prefer fetching only the rows needed. Keep downloadable assets static.
- `Luma.Fetch(id, callback)` calls `callback(document, source)` or `callback(nil, reason)`. A cache hit can be synchronous. `Luma.AssetInfo(id)` returns packed bytes, source, hash, disk policy, residency and optional progress. `Luma.Assets()` lists the catalog. A source is the last loading path, not a new download on every open.
- The server sends one reliable slice per active player per interval with a rotating starting player. A 15-second stall triggers one retry. These budgets apply to package data, excluding headers, manifests and other addons. No application bridge traffic goes to the game server automatically.

## Deployment boundaries

Install trusted code only. The HTML policy allows inline scripts and styles plus data images and fonts. Direct Lua execution from DHTML is disabled. This does not isolate untrusted script in the same document. A SHA-256 match verifies bytes against the server manifest and does not establish publisher identity. Never build executable code by concatenating player text. Keep permissions and authoritative changes in validated server-side game code.

Use lowercase mounted web paths, self-contained classic scripts and unique app IDs. Work from a server folder install. Restart for new addon folders, framework Lua changes or newly included Lua modules. The watcher handles existing web assets only. Use `luma_refresh my_counter` if a timestamp misses an edit. Use `luma_watch 0` outside development. There are no required keybinds, CDNs or npm dependencies.
