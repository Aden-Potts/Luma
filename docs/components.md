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
| `data-luma-class="owned:lu-text-good"` | Adds a class while the value is set. Separate several with spaces |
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

## Lists

Put `data-luma-each` on a `<template>`. Its content is repeated for every entry in the list.

```html
<ul class="lu-list">
  <template data-luma-each="items" data-luma-key="id">
    <li data-luma-class="item.owned:lu-text-good">
      <span class="lu-grow" data-luma-text="item.name"></span>
      <button class="lu-button" data-luma-click="buy" data-luma-send="item.id">Buy</button>
    </li>
  </template>
</ul>
<p data-luma-hide="items">Nothing for sale.</p>
```

```lua
app:SetState({items={{id=1, name="Medkit"}, {id=2, name="Armor", owned=true}}})
app:On("buy", function(id) print("buy", id) end)
```

- `item` is the entry and `index` is its position, starting at 1. Everything else still comes from the state.
- `data-luma-send` sends a value from the entry or the state. Use it instead of `data-luma-arg`, which sends fixed text.
- `data-luma-key` names a field that is different for every entry. Rows then keep their focus and typed text when the list is sorted or changed. Without it, rows are matched by position.
- For a list inside a list, add `data-luma-as="part"` to the inner template and use `part.name`.
- For thousands of rows, send pages as described in the [reference](reference.md#paging-a-large-dataset).

## Your own components

For something the attributes cannot do, register a component before the page finishes loading:

```js
LumaBind.component("countdown", (element, c) => {
  c.every(1000, draw);
  function draw() { element.textContent = Math.max(0, Math.round(c.props.ends - Date.now() / 1000)); }
  return draw;
});
```

```html
<span data-luma-component="countdown" data-luma-props="round"></span>
```

The function runs once for each element. The function it returns runs at the start and whenever its data changes. Without `data-luma-props` that is any state change.

| Member | Use |
| --- | --- |
| `c.props`, `c.state` | The current value of `data-luma-props`, and the whole state |
| `c.emit(name, data)` | Sends an event to Lua |
| `c.on(name, fn)`, `c.every(ms, fn)` | Listen and repeat. Both stop when the element's list row is removed |
| `c.cleanup(fn)` | Runs your own cleanup at that time |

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

## Animation

Add `data-lu-enter="up"` to play an effect when an element first appears, including new list rows. At most 40 play at once.

`LumaUI.animate(element, "pop")` plays one on demand and returns a promise. To remove something after it fades:

```js
await LumaUI.animate(row, "fade", {out: true, ms: 200});
row.remove();
```

The effects are `fade`, `up`, `down`, `left`, `right`, `pop` and `shake`.

## Messages in the page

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
