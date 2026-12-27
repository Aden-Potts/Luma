# Developer tools

Set `luma_dev 1` in the server console. It resets on every map change, so put it in `server.cfg` on a development server.

**Use it on development servers only.** While it is on, drafts are sent to everyone on the server, pages show their errors to players, and packages are larger.

## Errors

In developer mode a page reports script errors, unhandled promises, `console.error` and blocked files. Each one names your file and line. It appears in three places: a red bar in the page, the client console, and the editor's **Problems** list, where a click opens the line.

Luma also reports the mistakes that are otherwise silent:

- The page sent an event with no matching `app:On`.
- Lua sent an event with no matching `Luma.on`.
- An `app:On` handler failed.

Keep scripts in `.js` files. An error in a script inside your HTML names the file but often not the line.

`Luma.Problems()` returns the list, and the `LumaProblem` hook runs when it changes.

## Live updates

| You save | What happens |
| --- | --- |
| CSS, up to 48 KB per file | Open windows change in place. Scroll position, typed text and script variables stay |
| HTML or JavaScript | Open windows reload and get their Lua state again |
| Lua | Nothing. Reload the map |

A save that cannot be built keeps the last working version and prints the reason.

## The editor

`luma_edit [project]` needs developer mode and superadmin. It lists every registered app, including installed addons.

| Key | Action |
| --- | --- |
| Ctrl+S | Save |
| F5 | Save and preview |
| Tab, Shift+Tab | Indent, outdent |

- Saving writes a **draft** in `garrysmod/data/luma/dev`. It never changes your addon's files.
- A draft replaces the installed file while developer mode is on. If the installed file is newer, the installed file wins.
- **Revert to disk** drops a draft. The previous text is kept beside it as `.bak.txt`.
- If someone else saved the file since you opened it, the editor asks before overwriting.
- **Lua code to copy** shows an autorun file made from your project, including a handler for each event it sends.
- You can add files to draft projects. For an installed addon, add them to its `Luma.Register` call.
- Files over 256 KiB must be edited on disk.

`preview.json` holds the window size and made-up state for **Preview**. `hud`, `x` and `y` are optional.

```json
{ "width": 400, "height": 300, "state": { "count": 3 } }
```

## The command line tool

`tools/luma.ps1` runs outside the game, because GMod cannot write to the addons folder.

| Command | Effect |
| --- | --- |
| `luma.ps1 new my_shop -Template menu` | Creates a new addon |
| `luma.ps1 export my_shop` | Turns a draft project into a new addon |
| `luma.ps1 pull my_shop -Addon folder` | Copies drafts over an existing addon. Lists the changes first and needs `-Yes`. Old versions stay as `.bak` |

`new` and `export` never replace an existing folder.

## Security

- The server checks developer mode and superadmin on every request, and ignores everyone else.
- The editor can only open files that a registered app already lists. It cannot read or write Lua, configuration or other paths.
- A preview has no Lua handlers, so it cannot trigger gameplay.
- When developer mode is turned off, drafts and the editor are no longer served.

## Extending the editor

The editor is a normal Luma app in `web/luma/editor`. Its server operations are functions in `Luma.DevOps`, called with the request and the player after access is checked. `Luma.DevRequest(op, args, callback)` calls one from the client.
