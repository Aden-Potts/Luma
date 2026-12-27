// Connects HTML attributes to Lua state and events. Names are data, never code.
//   data-luma-text="money"         text of the element
//   data-luma-show="open"          hidden while the value is false, 0, "", an empty list or missing
//   data-luma-hide="open"          the opposite
//   data-luma-disabled="busy"      disables a control
//   data-luma-value="volume"       value of an input, select or progress bar
//   data-luma-click="buy"          sends "buy" on click, with data-luma-arg if present
//   data-luma-change="volume"      sends the new value when a control changes
//   data-luma-submit="search"      sends a form's named fields as one object
// A value may be a dotted path such as player.name.
(() => {
  "use strict";
  const own = Object.prototype.hasOwnProperty;
  const truthy = v => Array.isArray(v) ? v.length > 0 : !!v;
  const kinds = {
    text(el, v) { const t = v === undefined || v === null ? "" : String(v); if (el.textContent !== t) el.textContent = t; },
    show(el, v) { el.hidden = !truthy(v); },
    hide(el, v) { el.hidden = truthy(v); },
    disabled(el, v) { el.disabled = !!v; },
    value(el, v) {
      if (el.type === "checkbox") { el.checked = !!v; return; }
      const t = v === undefined || v === null ? "" : v;
      // Leave a field alone while someone is typing in it.
      if (String(el.value) !== String(t) && (el !== document.activeElement || el.type === "range")) el.value = t;
    }
  };
  let bound = [];
  document.addEventListener("focusout", e => {
    // Catch up on a value that arrived while this field was being edited.
    for (const item of bound) {
      if (item.el === e.target && item.kind === "value") setTimeout(() => {
        if (item.el !== document.activeElement) kinds.value(item.el, lookup(window.Luma.getState(), item.path));
      }, 0);
    }
  });
  function lookup(state, path) {
    let v = state;
    for (const key of path) {
      if (v === null || typeof v !== "object" || !own.call(v, key)) return undefined;
      v = v[key];
    }
    return v;
  }
  function apply(item, state, first) {
    const v = lookup(state, item.path);
    if (!first && Object.is(v, item.last)) return;
    item.last = v;
    kinds[item.kind](item.el, v);
  }
  // Call after adding elements by hand.
  function scan(root = document) {
    bound = bound.filter(item => item.el.isConnected);
    const known = new Map();
    for (const item of bound) known.set(item.el, (known.get(item.el) || "") + " " + item.kind);
    const state = window.Luma.getState();
    for (const kind of Object.keys(kinds)) {
      const name = "data-luma-" + kind;
      const list = Array.from(root.querySelectorAll("[" + name + "]"));
      if (root.matches && root.matches("[" + name + "]")) list.push(root);
      for (const el of list) {
        if ((known.get(el) || "").split(" ").includes(kind)) continue;
        const path = el.getAttribute(name).trim().split(".");
        if (path.some(p => !p)) { console.error("Empty " + name + " on <" + el.tagName.toLowerCase() + ">"); continue; }
        const item = {el, kind, path, last:undefined};
        bound.push(item);
        apply(item, state, true);
      }
    }
  }
  function argument(el) {
    const raw = el.getAttribute("data-luma-arg");
    if (raw === null) return {};
    return raw !== "" && String(Number(raw)) === raw ? Number(raw) : raw;
  }
  function read(el) {
    if (el.type === "checkbox") return el.checked;
    if (el.type === "range" || el.type === "number") return el.value === "" ? "" : Number(el.value);
    return el.value;
  }
  document.addEventListener("click", e => {
    const el = e.target.closest && e.target.closest("[data-luma-click]");
    if (el && !el.disabled) window.Luma.emit(el.getAttribute("data-luma-click"), argument(el));
  });
  document.addEventListener("change", e => {
    const el = e.target.closest && e.target.closest("[data-luma-change]");
    if (el) window.Luma.emit(el.getAttribute("data-luma-change"), read(e.target));
  });
  document.addEventListener("submit", e => {
    e.preventDefault();
    const el = e.target.closest("[data-luma-submit]");
    if (!el) return;
    const data = {};
    for (const field of el.elements) {
      if (field.name && !field.disabled && (field.type !== "radio" || field.checked)) data[field.name] = read(field);
    }
    window.Luma.emit(el.getAttribute("data-luma-submit"), data);
  });
  window.Luma.on("state", state => { for (const item of bound) if (item.el.isConnected) apply(item, state, false); });
  window.LumaBind = Object.freeze({scan});
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", () => scan());
  else scan();
})();
