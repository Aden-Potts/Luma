# Release notes

## 0.7.0-alpha.1 · December 27, 2026

- Console messages use colour, with a clear source for each error.
- Added `Luma.Chat`, `Luma.Reply` and `Luma.Print` for coloured chat and console messages. The server can send chat to a player, a list or everyone.
- Superadmins see in chat when developer mode changes or someone else saves a file.
- Added keyed lists with `data-luma-each`, plus `data-luma-class` and `data-luma-send`. The `menu` template no longer needs JavaScript for its list.
- Added components with automatic cleanup, `LumaBind.component`.
- Added `LumaUI.animate` and `data-lu-enter`.
- Windows can snap while dragged (`snap`) and return to where the player left them (`remember`, `app:ResetPlace()`).
- An empty list now counts as empty for `data-luma-show` and `data-luma-hide`.

## 0.6.0-alpha.1 · December 27, 2026

This release is about building with Luma.

- Added developer mode, `luma_dev 1` on the server. It is off by default and has no effect on players while off.
- Added an in-game editor, `luma_edit`, with drafts, previews, highlighting, problems and an event log. It needs developer mode and superadmin.
- Page errors now name the original file and line. Luma also reports events that nobody handles, in both directions.
- Saving a stylesheet updates open windows in place. Developer mode watches files without `luma_watch`.
- Added `luma_new` with `counter`, `menu` and `hud` templates, and `tools/luma.ps1` to create, export and update addons.
- Added the optional `luma.ui` components and `luma.bind` attributes.
- `Luma.Register` accepts `assets` and `icons` to embed images, fonts and silk icons.
- Added `app:Toggle()`, `Luma.Problems()`, `Luma.Preview()` and the `luma_problems` and `luma_preview` commands.
- Windows that open at the same time are much faster after the first time. Luma keeps up to two more browsers ready for two minutes after a window had to wait for one.
- Rewrote the documentation. The full reference moved to `docs/reference.md`.
- IDs `luma_editor` and `luma_desktop` are reserved.
- Update client and server together and reload the map.

## 0.5.3-alpha.1 · December 26, 2026

- Reopening a retained shared window is now about as quick as a native one when no other shared window is open. Before, new content often waited an extra browser frame, up to 17 ms.
- Update client and server together and reload the map.

## 0.5.2-alpha.1 · December 26, 2026

- Added `app:Prepare()`, `app:IsPrepared()` and the `prepare=true` window option. A prepared window loads and paints out of sight, so its first open takes about as long as a reopen.
- State written every frame is sent at most once per 8 ms. A lone change still leaves immediately, the last value always arrives, and events and replies always carry pending state ahead of them. `Flush()` still forces delivery.
- Hidden shared frames keep their layout, which makes most shared reopens faster.
- All hidden shared views together use one slot of `luma_retained_views`, since they live in one browser.
- The spare browser is replaced after 0.1 seconds instead of 0.5.
- Update client and server together and reload the map.

## 0.5.1-alpha.1 · December 26, 2026

- New windows open into a pre-warmed blank browser. Set `luma_warm 0` on the client to turn this off. Documents over 512 KiB, and windows opened before the spare is ready, use the previous path.
- Shared views mount without waiting for the host page to report back.
- Events sent in the same frame share one browser call. Events emitted in the same browser task share one native call. Order and per-event validation are unchanged. The first event in a frame still leaves immediately.
- `Patch` and `Schedule` encode only the keys they change. `SetState` sends a patch when at most half of the keys differ, so pages can receive a `patch` event after `SetState`. The `state` event is unchanged.
- Fixed `SetState` followed by `Patch` on a hidden retained window losing the `SetState` changes.
- `callsIn` and `callsOut` in `Stats()` count combined calls. `Luma.Resources()` adds `warm`, `warmHits` and `warmMisses`.
- Update client and server together and reload the map.

## 0.5.0-alpha.1 · December 26, 2026

- Added the optional `shared` renderer. Up to 16 logical windows can use one HTML panel. Native remains the default and DHTML is still available.
- Added configurable centered workspace bounds, per-frame message routing, focus management, shared retention accounting and host diagnostics.
- Added a two-window vanilla JS and jQuery demo and shared-browser tests in the optional companion addons.
- The server reserves `luma_desktop` in addition to the 64 user packages. Update client and server together and reload the map.

## 0.4.2-alpha.1 · December 26, 2026

- Reduced the cost of building many similar outbound JavaScript strings by varying a numeric comment at the start of each script. Both renderers keep the same JSON validation, escaping, message ordering and API. Payload counters still measure JSON bytes only.

## 0.4.1-alpha.1 · December 26, 2026

- The default view uses one HTML panel with a Luma-owned callback. Select `renderer="dhtml"` or `luma_renderer dhtml` for compatibility. Public event and request APIs are unchanged.
- Hidden view budgets and profile estimates now account for texture padding. The same budget may evict large views sooner. The inspector identifies each renderer.
- Luma Lab can test either renderer and compare plain panels, empty browsers, loaded documents, fresh views and retained views across six sizes.

## 0.4.0-alpha.1 · December 26, 2026

- Added client Lua page providers and JS page consumption with bounded requests, async consumers, cancellation and early stop.
- Foreground fetches can interrupt one preload. Resume validates the ID, hash and byte range, then verifies the complete download. Added transfer counters and request throttling.
- Added an optional read-only Scene Explorer demo with virtual rows, local filtering and 60-second retention.
- Upgrade client and server modules together. A clean map reload or restart is required for new autorun files. The 0.3 release remains available separately.

## 0.3.0-alpha.1 · December 26, 2026

- Added timed retention, per-client limits for hidden panel count and estimated surface bytes, and automatic least-recently-hidden eviction. Existing boolean retention now respects the shared budgets.
- Added targeted release, hidden-window trimming, expiry-aware reopen and lifecycle counters in the inspector and exported profiles.
- Closing windows awaiting assets detaches pending callbacks. App state survives browser disposal. There is no cross-app DHTML pooling.
- Expanded the optional in-game suite with lifetime, budget, timer and resumption tests.

## 0.2.0-alpha.1 · December 26, 2026

- Added ordered JS and Lua event batches, state patches, scheduled flushes and key watchers. Fixed duplicate delivery when equivalent Lua tables serialize in a different order.
- Added HUD mode, interactive toggling, size bounds, focus and resize controls. Retained panels resynchronize state. Closing an unready window removes its readiness timer.
- Added UTF-8 byte checks, structured JSON parsing, queue byte limits, response validation, internal event reservations and request cleanup.
- Added dependency ordering for local libraries, a shared server transfer budget, bounded retries, foreground fetch priority, document cache eviction and opt-in web file watching.
- Added a native inspector, profile export and targeted reload. Added a supply manager and optional Luma Lab benchmarks.
- Kept the client-side API for both 0.1 counter examples. Use named keys for state, keep assets under lowercase `web/` paths, and rename custom Lua-to-browser events called `ready`, `state` or `patch`. Upgrade the framework and examples together and reconnect existing players.

## 0.1.0-alpha.1

First standalone manual install with server-assembled web assets, compressed delivery, disk caching, vanilla JS and optional built-in jQuery counters.
