# API reference

Everything Luma offers, in detail. New to Luma? Start with [getting started](getting-started.md).

## Commands

| Command | Where | Effect |
| --- | --- | --- |
| `luma_dev 1` | Server | Developer mode. See [developer tools](developer-tools.md) |
| `luma_new my_app menu` | Server console | Create a draft project from a template. Needs developer mode |
| `luma_edit my_app` | Client | Open the in-game editor. Needs developer mode and superadmin |
| `luma_preview my_app` | Client | Open one page with the state in its `preview.json` |
| `luma_problems` | Client | Print page and handler errors seen in developer mode |
| `luma_example` | Client | Toggle the preloaded vanilla counter |
| `luma_jquery` | Client | Toggle the lazy-loaded jQuery counter |
| `luma_demo` | Client | Search 5,000 generated parts, simulate an order, resize the window or pin the HUD |
| `luma_explorer` | Client | Inspect local entity classes, models, coordinates and distances. Refresh reads another snapshot |
| `luma_hud` | Client | Toggle the input-transparent order summary |
| `luma_inspect` | Client | Toggle the native window and package inspector |
| `luma_profile` | Client | Print and write a snapshot to `data/luma/profile.json` |
| `luma_reload my_counter` | Client | Remount matching open windows from current assets |
| `luma_stats` | Client | Inspect packed sizes, sources and hash prefixes |
| `luma_cache 0` | Client | Skip future disk reads and writes. Set to 1 to re-enable |
| `luma_memory_mib 12` | Client | Limit unpacked document cache to 4–64 MiB, enforced on insert |
| `luma_warm 0` | Client | Stop keeping one blank browser ready for the next window. Set to 1 to re-enable |
| `luma_cache_clear` | Client | Remove Luma hash cache entries and release cached documents |
| `luma_watch 1` | Server | Watch web file size and modification time once a second. Off by default |
| `luma_packages` | Server console | Print file counts, raw and packed bytes and hash prefixes |
| `luma_budget_kib 128` | Server | Share 16–1024 KiB of package payload per 100 ms across downloads |
| `luma_refresh` | Server console | Rebuild registered web assets. Changed windows reopen with their latest Lua state |
| `luma_chunk_kib 16` | Server | Set the per-client chunk size from 1 to 16 KiB per 100 ms |

The `luma_example`, `luma_jquery`, `luma_demo`, `luma_explorer` and `luma_hud` commands need the optional `luma_example` addon.

## Registering an app

`Luma.Register(id, options)` runs on the server. Paths are relative to `root`, lowercase, and read from GMod's mounted files.

| Option | Meaning |
| --- | --- |
| `root` | Folder with your files, such as `"web/my_shop"`. Required |
| `entry` | HTML file. Defaults to `index.html`. A fragment or a full document both work |
| `styles`, `scripts` | Files to include, in order |
| `requires` | Libraries to include first: `"luma.ui"`, `"luma.bind"`, `"jquery"` or your own |
| `assets` | Images and fonts to embed. Refer to them as `asset:logo.png` in HTML, CSS or JS |
| `icons` | GMod's 16 px silk icons to embed. Refer to them as `icon:heart` |
| `preload` | Download after joining instead of on first open |
| `cache` | Set to `false` to keep the package out of the client's disk cache |
| `jquery` | Include the jQuery that ships with GMod |

Embedded files may be up to 1 MiB each. A document may be up to 4 MiB, and 1 MiB compressed, so refer to a large image once, from CSS. The page policy blocks remote files, linked files and `eval`.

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
- `app:Open()` requests missing assets and opens the selected browser view. `app:Close()` removes the panel by default. Set `retain=true` to hide a ready view instead. Hidden documents may retain browser resources. `app:Destroy()` releases the view and handlers permanently.
- `app:Toggle()` closes an open window and opens a closed one.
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
| `snap=true` | A dragged window snaps to the screen edges and centre. Hold Alt to place it freely |
| `remember=true` | Keeps the place, and the size if resizable, after the player moves the window. Stored on the client for each screen size. Pass a string to share or rename the entry. Not available with `renderer="shared"` |
| `app:ResetPlace()` | Forgets that place and returns to the starting one |
| `draggable=true`, `resizable=true` | Put `data-luma-drag` on a title bar and `data-luma-resize` on a bottom-right grip |
| `hud=true` | Opens without a popup, mouse capture or keyboard focus |
| `app:SetInteractive(bool)`, `app:Focus()` | Enable or disable input, or focus a visible interactive window |
| `app:Resize(w,h)`, `app:SetPos(x,y)`, `app:Center()` | Change bounds. Position and size survive remounts |
| `app:Reload()` | Rebuild the view, preserving client Lua state and handlers. JS variables, selection and scroll reset |
| `app:Stats()`, `Luma.Windows()`, `Luma.Profile()` | Get counters, a list of live or retained instances, or an inspector snapshot |

Fresh handshakes fire `LumaOpened` after state and queued messages have been submitted. The browser's `ready` event signals connection and can precede the initial state. Subscribe before the handshake. `LumaResumed` fires when a retained hidden view is shown. Hidden views ignore incoming messages and may still run JS timers. Destroy views when finished. Escape requests close unless the page handles the key first.

## Messages to players and the console

```lua
Luma.Chat(ply, "good", "Purchase complete")   -- server: a player, a list, or nil for everyone
Luma.Chat("error", "Not enough money")        -- client: the local player
Luma.Reply(ply, "warn", "Usage: my_command <name>")  -- server: chat for a player, console otherwise
Luma.Print("error", "my_shop", "app.js:3", "x is not defined")  -- console, both sides
```

The kinds are `info`, `good`, `warn` and `error`. In `Luma.Print` the last value is the message and the ones before it say where it came from. Chat text is cut at about 400 bytes. Every message starts with a `[Luma]` tag.

## Managing browser lifetime

```lua
local inventory = Luma.Create("inventory", {
    width=720, height=480, retain=60
})
-- Closing hides a ready browser for up to 60 seconds.
-- Reopening before eviction reuses that same document.
```

| retain | After Close |
| --- | --- |
| omitted, false or 0 | Remove the browser immediately |
| positive number | Keep the browser for up to that many seconds after each close |
| true | No expiry deadline. The client's retention limits still apply |

Only fully ready windows qualify. A browser belongs to one app instance throughout its lifetime. Different windows never share DOM state, timers, or callbacks. Treat reuse as an optimization. Restore important state from Lua in case the view is evicted. Hiding a document does not guarantee its JS timers stop. Avoid retaining private content after logout.

- `app:IsRetained()` tests whether the hidden document is still mounted. `app:Release()` discards that instance's hidden browser while preserving its Lua handlers, state and ability to reopen. It leaves visible windows alone. `app:Destroy()` is permanent.
- `luma_retained_views 3` and `luma_retained_mib 16` set client budgets. Zero disables retention. Oldest hidden views leave first, including when budgets shrink. Reopening removes a window from the hidden list. A view too big to fit by itself is discarded immediately. Visible views are never evicted. A single timer checks every 250 ms while any view is retained. Opening also checks elapsed time.
- `app:SurfaceBytes()` rounds width and height up to independent powers of two and multiplies them by four bytes per pixel. For example, 350 × 100 counts as 512 × 128, or 256 KiB. This bounds one RGBA surface equivalent. Browser processes, JS heap, GPU copies and native overhead can consume more. The separate document cache uses `luma_memory_mib`.
- `luma_trim` or `Luma.Trim()` releases all hidden browsers. `LumaDiscarded(app, reason)` reports `expired`, `evicted` or `trimmed`. Normal destruction, external removal and asset invalidation are separate lifecycle paths.
- `Luma.Resources()` reports live counts, hidden surface usage, limits, client Lua heap KiB, and cumulative creation, release, resume and discard counts. `luma_inspect` shows the budgets and remaining time. `luma_profile` exports the details.
- When waiting on an asynchronous asset, `Luma.Fetch` returns a cancellation function. Closing a loading view detaches its callback. A shared download can still finish and populate the cache.

## Warm browser

Luma keeps one hidden, blank 8 × 8 browser ready and writes the next app's document into it, which avoids browser startup and a page navigation. Each spare serves one window once and is never reused, so nothing carries over between apps. A replacement is created about a tenth of a second after the last open. When a window finds no spare, Luma keeps one more ready for two minutes, up to three, so windows that open together get faster after the first time. On the test PC the idle spare used about 16 MiB of private memory in its own process, all of it released by `luma_warm 0`.

The page connects after its own `load` handlers, and after jQuery ready callbacks when jQuery is present. Subscribe by then. Code that subscribes later, for example from its own timer, can miss early events and should read `Luma.getState()` or use `Luma.watch`.

## Prepared windows

```lua
local menu = Luma.Create("quick_menu", {
    width=260, height=200, renderer="shared", prepare=true, retain=true
})
-- Mounted after joining, one window at a time. The first Open is already painted.
```

- `prepare=true` prepares a registered app after the client joins. `app:Prepare()` does it on demand. Use `retain=true` as well to keep later opens fast.
- A prepared page runs its scripts and can call Lua before it is seen. `IsOpen()` stays false, and `LumaOpened` fires on the first `Open`. State set in the meantime is delivered. Input stays off.
- Prepared windows count toward the retention limits. Preparing is skipped when the window, or the whole shared workspace, exceeds `luma_retained_mib`. An evicted window opens normally.
- `prepare` has no effect with the DHTML renderer.

For many small HUDs and menus, prefer `renderer="shared"` with a compact workspace. On the test PC eight 250 × 120 windows used about 139 MiB as native browsers and 28 MiB shared.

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

## Paging a large dataset

Use a page provider for client Lua data that would overflow a single message. Keep pages within the regular 64 KiB envelope and field limits. The provider receives a zero-based offset, a requested row count, optional filter data, and its app. Return a dense array and a boolean indicating the last page. A final empty page is allowed.

```lua
-- inventory is a stable local array of small JSON-safe records.
app:Provide("stock",function(offset,limit,filter,view)
    local page={}
    for i=offset+1,math.min(offset+limit,#inventory) do
        page[#page+1]=inventory[i]
    end
    return page,offset+#page>=#inventory
end)
```

```js
async function populate(signal) {
  const total = await Luma.eachPage("stock", async (rows, offset) => {
    await renderPage(rows, offset);
  }, {limit: 64, signal});
  return total;
}
```

Define `renderPage` in your app. Handle rejected promises at the caller. Return `false` from the consumer to stop after a page. Each invocation waits for the previous consumer before sending its next request. The result counts rows delivered. A supplied abort signal stops future requests and discards a late response once the in-flight request settles. It cannot interrupt a running Lua handler. Limit defaults to 100 (1–256), and maxPages defaults to 256 (1–4,096). Options also accept a JSON-safe `filter`. Validate it in Lua.

Providers use the same namespace and synchronous return contract as `app:On`. Use `app:Off` to remove one. Keep a stable ordering during each scan. Do not run concurrent scans over a shared mutable snapshot. The optional Scene Explorer demonstrates this flow with 48-row pages, a local filter, and 60-second retention. It is a read-only development example. Only install samples on servers where you want them available.

## Delivery and profiling

A missing asset goes into a foreground FIFO when requested by an app. An unrelated disk hit can finish during a download. A foreground miss can pause one background preload at the next validated nonfinal chunk. The client keeps that prefix in memory and later asks for the remaining bytes by offset. The server accepts ranges only for a registered ID and matching package hash. The client verifies the entire reassembled package before use. A changed hash invalidates the partial data. There is no persisted partial download across connections.

`Luma.Delivery()` and `Luma.Profile().delivery` expose cumulative bytes, chunks, completed network loads, memory and disk hits, evictions, retries, failed loads, cancellations and preload interruptions. The active and paused IDs, waiting package count, buffered packed bytes and resident document bytes reflect current usage. Bytes count accepted chunks and exclude transport headers and discarded in-flight chunks. The server retains one send job per player and applies the shared budget, per-player slice cap and a request token bucket.

## Deployment boundaries

Install trusted code only. The HTML policy allows inline scripts and styles plus data images and fonts. The native bridge accepts a single string through `lumaNative.send`. The DHTML fallback disables direct Lua execution. This does not isolate untrusted script in the same document. A SHA-256 match verifies bytes against the server manifest and does not establish publisher identity. Never build executable code by concatenating player text. Keep permissions and authoritative changes in validated server-side game code.

Use lowercase mounted web paths, self-contained classic scripts and unique app IDs. Work from a server folder install. Restart for new addon folders, framework Lua changes or newly included Lua modules. The watcher handles existing web assets only. Use `luma_refresh my_counter` if a timestamp misses an edit. Use `luma_watch 0` outside development. There are no required keybinds, CDNs or npm dependencies.

## Browser selection and JavaScript functions

The default `native` renderer uses a single built-in GMod HTML panel for layout, input and Chromium. Luma binds its own callback directly and sends JSON to the connected document. The client needs no extra binary. This still uses VGUI under the hood. The optional inspector also uses Derma.

Set `renderer="dhtml"` in the options to use the earlier two-panel implementation, or run `luma_renderer dhtml` on the client to change the default for future instances. Use `luma_renderer native` to switch back. Explicit options take precedence. Check `app:Stats().renderer` in Lua. The native path omits DHTML helper functions. Use the public Luma APIs on either renderer.

Register JavaScript functions in your own package and call them by event name. For example, include a heading with `id="title"` and add this in the app script.

```js
function updateTitle({ text }) {
  document.getElementById("title").textContent = text;
}
const unsubscribe = Luma.on("title.update", updateTitle);
```

On the client, use the same window object each time the menu opens.

```lua
local menu = Luma.Create("my_menu", { renderer="native", retain=60 })
local function showMenu(title)
    menu:Open()
    menu:Emit("title.update", {text=title})
end
```

Use `app:On` and `Luma.request` for calls from JavaScript that need a Lua response. The page never selects arbitrary Lua functions. Reopening a retained window avoids repeated texture creation. A fresh window still creates a browser surface even with the direct bridge.

## Shared windows (experimental)

Use this option when several menus belong to the same workspace. The standard renderer remains the default. Sharing combines the browser texture and the input panel. Each child keeps a separate document, styles, JS state and message channel. It still needs memory and browser work. This is a single GMod HTML panel and still uses VGUI.

```lua
-- Client realm. Configure the workspace once before opening any shared views.
Luma.Shared.SetSize(1024, 512)
local function view(id, x)
    return Luma.Create(id, {
        renderer="shared", width=470, height=420,
        x=x, y=46, draggable=true
    })
end
local left = view("my_inventory", 30)
local right = view("my_details", 524)
left:Open()
right:Open()
-- Register the two packages on the server as usual.
-- Call left:Destroy() and right:Destroy() when finished.
```

With the optional examples installed, run `luma_shared_demo` to open the vanilla JS and jQuery counters together. Run it again to close the pair.

- One client-wide workspace supports up to 16 mounted or retained views. Configure it in one place. `Luma.Shared.SetSize()` restores fullscreen. Size changes require all shared views to be released. `Luma.Shared.Size()` returns the effective width and height, capped to the display. Coordinates are relative to the centered workspace. Existing drag and resize handles work inside its bounds.
- A visible interactive view enables the host's input. The entire host rectangle can intercept game input, including transparent gaps. HUD-only workspaces turn off input. Other VGUI panels can be above or below the whole workspace. They cannot interleave with its children.
- Prefer a compact workspace. At 2560 × 1440, fullscreen can require a padded 4096 × 2048 surface (32 MiB). A 1024 × 512 workspace uses 2 MiB for the same estimate. Closing the last view releases the host unless a view is retained. The retention budget charges the whole shared surface once if any children are retained. Large workspaces may exceed the default budget.
- `Luma.Resources().shared` includes physical host creation and release counters, current views, dimensions, and estimated bytes while active. Window creation and release totals cover logical app views. `Luma.Profile()` reports shared texture bytes at the resource level to avoid double counting.
- The reserved `luma_desktop` package uses normal asset delivery on demand. Package and client code must be upgraded together. Refresh the map after installing. The shared view expects the bundled JS runtime. Keep app code independent of panel internals. In particular, direct `app.web` scripting would address the parent.
- The shell uses sandboxed frames with scripts, a per-frame MessageChannel, a per-host callback credential and a distinct route on every remount. These guard against accidental cross-talk. Use trusted packages only. Browser storage and some origin-dependent APIs may be unavailable in a sandboxed document. Hidden documents may continue running timers. A browser failure can affect the whole group. Use `renderer="native"` for independent windows or `renderer="dhtml"` for compatibility.
