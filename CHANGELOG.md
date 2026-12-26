# Release notes

## 0.2.0-alpha.1 · December 26, 2026

- Added ordered JS and Lua event batches, state patches, scheduled flushes and key watchers. Fixed duplicate delivery when equivalent Lua tables serialize in a different order.
- Added HUD mode, interactive toggling, size bounds, focus and resize controls. Retained panels resynchronize state. Closing an unready window removes its readiness timer.
- Added UTF-8 byte checks, structured JSON parsing, queue byte limits, response validation, internal event reservations and request cleanup.
- Added dependency ordering for local libraries, a shared server transfer budget, bounded retries, foreground fetch priority, document cache eviction and opt-in web file watching.
- Added a native inspector, profile export and targeted reload. Added a supply manager and optional Luma Lab benchmarks.
- Kept the client-side API for both 0.1 counter examples. Use named keys for state, keep assets under lowercase `web/` paths, and rename custom Lua-to-browser events called `ready`, `state` or `patch`. Upgrade the framework and examples together and reconnect existing players.

## 0.1.0-alpha.1

First standalone manual install with server-assembled web assets, compressed delivery, disk caching, vanilla JS and optional built-in jQuery counters.
