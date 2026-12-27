# Performance

## What to expect

Milliseconds from the call until the new content is on screen. These are medians from one PC at 2560 × 1440 on a local server. See [how this was measured](#how-this-was-measured).

| A 1000 px board with up to 512 rows | 0.5.0 | 0.5.2 | 0.6.0 |
| --- | ---: | ---: | ---: |
| First open | 112 | 38 | 40 |
| First open, shared renderer | 130 | 51 | 54 |
| Reopen a kept window | 5.0 | 4.9 | 4.9 |
| Reopen a kept window, shared renderer | 21.4 | 9.8 | 4.8 |
| Select, filter or clear | 8-11 | 8-9 | 8-10 |

| Small windows | One spare browser (0.5.3) | 0.6.0 |
| --- | ---: | ---: |
| Two opened together, until both show | 97 | 22 |
| Three opened together, until all show | 104 | 33 |

The first time in a session that windows open together, the extra ones still take about 80 to 100 ms.

| 260 × 200 menu, 0.6.0 | First open | Reopen | Click |
| --- | ---: | ---: | ---: |
| VGUI | 3.6 | 2.8 | 2.8 |
| Luma | 24 | 5.1 | 6.0 |
| Luma, prepared | 1.8 | 4.8 | 4.9 |

| Sending data, Lua time per call | 0.5.0 | 0.6.0 |
| --- | ---: | ---: |
| `Patch` one of 200 keys | 418 us | 10 us |
| `SetState` with one of 200 keys changed | 687 us | 47 us |
| `Emit` in a burst of 32 | 8.2 us | 5.4 us |

Developer mode makes pages about 6 KB larger. Do not measure with it on.

## Make it fast

1. **Keep windows people reopen.** `retain=60` keeps a closed window for a minute, and reopening it takes about 5 ms.
2. **Prepare windows people expect at once.** `prepare=true` with `retain=true` loads a menu after joining, so even the first open is quick.
3. **Send only what changed.** Use `app:Patch({money=5})` instead of sending the whole state again.
4. **Page long lists.** Send rows in parts with `app:Provide` and `Luma.eachPage`. One packet is limited to 64 KiB.
5. **Send on change, not every frame.** Compare in Lua first. A page redraws at 60 Hz at most.
6. **Use one shared browser for several small windows.** `renderer="shared"` with a compact `Luma.Shared.SetSize` used 28 MiB for eight windows, against 139 MiB as separate ones.
7. **Avoid heavy CSS on large areas.** Big blurs and shadows cost more than anything Luma does.

## Memory

- An open window uses about 17 MiB in its own process. One blank spare browser adds about 16 MiB. `luma_warm 0` turns it off.
- **Every closed browser leaves some memory behind until the game restarts.** It is about the size of its texture: 2 MiB for a 1000 × 500 window, and too little to measure for a 60 × 60 one. A plain GMod `HTML` panel without Luma does the same, so Luma cannot free it.
- Reusing a window avoids this. Sixty reopens of a kept window added nothing. Prefer `retain` for anything opened often, and avoid changing a window's size again and again, which also leaves memory behind.

## VGUI or Luma?

VGUI wins for a tiny element that changes every frame, and it opens instantly. Luma is a good fit for anything with layout, text, lists or styling. In the 0.5.2 board test, Luma ran at a higher frame rate than the VGUI version of the same board.

## Check your own app

- `luma_inspect` shows every window, its size, its traffic and its open time.
- `luma_profile` saves the same numbers to `data/luma/profile.json`.
- `app:Stats().readyMs` is the time until the page connected.

## How this was measured

Times come from copying a small marker out of the browser's texture each frame. The board figures use 18 opens for each older version and 30 for 0.6.0. The menu uses 8, and windows opened together use 10. Versions were measured in different sessions, except that 0.5.3 and 0.6.0 were alternated and matched within normal variation. Expect different numbers on your PC. Frame rates between versions are not compared, because the game itself drifted by 10% or more between runs.
