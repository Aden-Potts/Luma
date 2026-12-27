# Components and bindings

Add `requires = {"luma.ui"}` to `Luma.Register` for both parts of this page. Use `"luma.bind"` for the bindings alone.

## Bindings

Attributes connect HTML to Lua without JavaScript. A name is a key in the state, or a dotted path such as `player.name`. Values are shown as plain text, so player names are safe.

| Attribute | Effect |
| --- | --- |
| `data-luma-text="money"` | Shows the value |
| `data-luma-show="open"` | Hides the element while the value is false, 0, empty or missing |
| `data-luma-hide="open"` | The opposite |
| `data-luma-disabled="busy"` | Disables a button or field |
| `data-luma-value="volume"` | Sets an input, checkbox, select or progress bar |
| `data-luma-click="buy"` | Sends an event on click. Add `data-luma-arg="12"` to send a value |
| `data-luma-change="volume"` | Sends the new value when a field changes |
| `data-luma-submit="search"` | On a form: sends its named fields as one table |

```html
<form data-luma-submit="search">
  <input class="lu-input" name="query">
  <label><input type="checkbox" name="owned"> Owned only</label>
  <button class="lu-button lu-primary">Search</button>
</form>
```

```lua
app:On("search", function(data) print(data.query, data.owned) end)
```

`data-luma-click` sends an empty table when there is no `data-luma-arg`. A number in the attribute arrives as a number. If your script adds elements with these attributes later, call `LumaBind.scan(element)`.

An input that someone is typing in is left alone, and catches up when it loses focus.

## Components

These are plain CSS classes.

| Class | Use |
| --- | --- |
| `lu-window`, `lu-title`, `lu-body` | A full window with a title bar. Put `data-luma-drag` on the title |
| `lu-card` | A bordered panel |
| `lu-row`, `lu-col`, `lu-grid`, `lu-grow` | Layout |
| `lu-button`, plus `lu-primary` or `lu-danger` | Buttons |
| `lu-close` | The close button in a title bar |
| `lu-input` | Text fields and selects |
| `lu-badge`, plus `lu-good`, `lu-warn`, `lu-bad` | Small labels |
| `lu-bar` on `<progress>`, plus `lu-good` or `lu-bad` | Progress bars |
| `lu-list`, `lu-table` | Lists and tables |
| `lu-tabs`, `lu-tab` | Tabs. See below |
| `lu-dim`, `lu-big`, `lu-text-good`, `lu-text-warn`, `lu-text-bad` | Text |

```html
<div class="lu-tabbed">
  <nav class="lu-tabs">
    <button class="lu-tab lu-active" data-lu-tab="stats">Stats</button>
    <button class="lu-tab" data-lu-tab="log">Log</button>
  </nav>
  <section data-lu-panel="stats">...</section>
  <section data-lu-panel="log">...</section>
</div>
```

`LumaUI.toast("Saved", "good")` shows a short message in the corner. The second argument is `good`, `warn`, `bad` or nothing.

## Change the look

Override the variables in your own stylesheet:

```css
:root { --lu-accent: #e0784c; --lu-bg: #15181d; --lu-radius: 2px; }
```

The full list is at the top of `web/luma/ui/ui.css`.

## Images, icons and fonts

```lua
Luma.Register("my_shop", {
    root = "web/my_shop",
    assets = {"logo.png", "title.woff2"},
    icons = {"heart", "coins"}
})
```

```html
<img src="asset:logo.png"> <img src="icon:heart">
```

```css
@font-face { font-family: Title; src: url(asset:title.woff2); }
```

Files are embedded in the page. Supported types are PNG, JPEG, GIF, WebP, SVG, WOFF, WOFF2 and TTF. Icon names are the files in GMod's `materials/icon16`.
