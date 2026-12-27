// Connects HTML attributes to Lua state and events. Names are data, never code.
//   data-luma-text="money"         text of the element
//   data-luma-show="open"          hidden while the value is false, 0, "", an empty list or missing
//   data-luma-hide="open"          the opposite
//   data-luma-disabled="busy"      disables a control
//   data-luma-value="volume"       value of an input, select or progress bar
//   data-luma-class="on:active"    adds a class while the value is set. Separate several with spaces
//   data-luma-click="buy"          sends "buy" on click, with data-luma-arg or data-luma-send if present
//   data-luma-change="volume"      sends the new value when a control changes
//   data-luma-submit="search"      sends a form's named fields as one object
//   <template data-luma-each="items" data-luma-key="id">  one copy per entry, as "item" and "index".
//                                  data-luma-as="part" renames "item", for lists inside lists
//   data-luma-component="clock"    runs a component registered with LumaBind.component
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
  const components = new Map();
  // Each scope owns the bindings of the page or of one list entry. Which scope an element
  // is in follows from where it sits between a row's markers, so elements may be moved.
  const root = {items: [], locals: null};
  const bound = new WeakMap();
  const starts = new WeakMap(), stops = new WeakMap();
  // Above zero while new elements are still outside the page, so they are not swept away.
  let busy = 0;
  function nearest(node) {
    for (let n = node; n; n = n.parentNode) {
      let closed = 0;
      for (let p = n.previousSibling; p; p = p.previousSibling) {
        if (p.nodeType !== 8) continue;
        if (stops.has(p)) closed++;
        else if (starts.has(p) && closed-- === 0) return starts.get(p);
      }
    }
    return root;
  }
  let state = window.Luma.getState();

  function lookup(path, scope) {
    let v = state, i = 0;
    for (let s = scope; s; s = s.parent) {
      if (s.locals && own.call(s.locals, path[0])) { v = s.locals[path[0]]; i = 1; break; }
    }
    for (; i < path.length; i++) {
      if (v === null || typeof v !== "object" || !own.call(v, path[i])) return undefined;
      v = v[path[i]];
    }
    return v;
  }
  function parse(el, name, value) {
    const path = value.trim().split(".");
    if (path.every(Boolean)) return path;
    console.error("Empty name in " + name + " on <" + el.tagName.toLowerCase() + ">");
  }
  function update(scope) {
    for (const item of scope.items) {
      if (item.dead) continue;
      if (item.run) { item.run(); continue; }
      const v = lookup(item.path, scope);
      if (item.done && Object.is(v, item.last)) continue;
      item.last = v;
      item.done = true;
      item.set(v);
    }
  }
  function drop(item) {
    item.dead = true;
    bound.delete(item.el);
    if (item.stop) item.stop();
  }
  function destroy(scope) {
    scope.dead = true;
    for (const item of scope.items) drop(item);
    scope.items = [];
  }
  // Releases whatever belonged to elements that scripts have removed from the page.
  function sweep(scope) {
    scope.items = scope.items.filter(item => {
      if (item.el.isConnected) { if (item.rows) for (const row of item.rows.values()) sweep(row); return true; }
      drop(item);
      return false;
    });
  }
  // Everything between a row's two markers belongs to it, including nested rows.
  function range(row) {
    const nodes = [row.start];
    for (let n = row.start; n !== row.stop && n.nextSibling;) nodes.push(n = n.nextSibling);
    return nodes;
  }

  // Reuses rows by key, so focus, typed text and animations survive an update.
  function each(el, scope) {
    const name = el.getAttribute("data-luma-each"), path = parse(el, "data-luma-each", name);
    if (!path) return;
    const keyName = el.getAttribute("data-luma-key"), as = el.getAttribute("data-luma-as") || "item", rows = new Map();
    const end = document.createComment("luma");
    el.parentNode.insertBefore(end, el.nextSibling);
    let last, warned = false;
    scope.items.push({
      el, rows,
      run() {
        const value = lookup(path, scope), list = Array.isArray(value) ? value : [];
        if (value === last && value !== undefined) { for (const row of rows.values()) update(row); return; }
        last = value;
        const used = new Set(), order = [];
        list.forEach((item, i) => {
          let key = keyName && item && typeof item === "object" ? item[keyName] : i;
          if (key === undefined || used.has(key)) {
            if (keyName && !warned) { warned = true; console.error('data-luma-key="' + keyName + '" must be present and unique in ' + name); }
            key = "\u0000" + i;
          }
          used.add(key);
          let row = rows.get(key);
          if (!row) {
            const copy = document.importNode(el.content, true);
            row = {items: [], parent: scope, locals: {[as]: item, index: i + 1}, start: document.createComment(""), stop: document.createComment("")};
            copy.insertBefore(row.start, copy.firstChild);
            copy.appendChild(row.stop);
            starts.set(row.start, row);
            stops.set(row.stop, row);
            rows.set(key, row);
            busy++;
            try { bindChildren(copy, scope); } finally { busy--; }
          } else {
            row.locals[as] = item;
            row.locals.index = i + 1;
          }
          order.push(row);
        });
        for (const [key, row] of rows) {
          if (used.has(key)) continue;
          const nodes = range(row);
          destroy(row);
          for (const node of nodes) node.remove();
          rows.delete(key);
        }
        // Walk backwards and move only what is out of place. Moving a row drops its
        // focus, so give it back along with the text selection.
        const focused = document.activeElement;
        let selection;
        try { selection = [focused.selectionStart, focused.selectionEnd]; } catch (_) {}
        let next = end;
        for (let i = order.length - 1; i >= 0; i--) {
          const {start, stop} = order[i];
          if (stop.nextSibling !== next || stop.parentNode !== end.parentNode) {
            const part = document.createDocumentFragment();
            part.append(...range(order[i]));
            end.parentNode.insertBefore(part, next);
          }
          next = start;
        }
        if (focused && focused !== document.activeElement && focused.isConnected) {
          focused.focus({preventScroll: true});
          try { if (selection && selection[0] !== null) focused.setSelectionRange(...selection); } catch (_) {}
        }
        for (const row of order) update(row);
      },
      stop() {
        for (const row of rows.values()) { const nodes = range(row); destroy(row); for (const node of nodes) node.remove(); }
        rows.clear();
        end.remove();
      }
    });
  }

  function mount(el, scope) {
    const name = el.getAttribute("data-luma-component"), make = components.get(name);
    if (!make) { console.error("Unknown component " + name + ". Register it with LumaBind.component before the page finishes loading"); return; }
    const path = el.hasAttribute("data-luma-props") ? parse(el, "data-luma-props", el.getAttribute("data-luma-props")) : null;
    let cleanups = [];
    const later = fn => { if (cleanups) cleanups.push(fn); else fn(); };
    const stop = () => { const list = cleanups || []; cleanups = null; for (const fn of list) try { fn(); } catch (err) { console.error(err); } };
    const context = Object.freeze({
      get props() { return path ? lookup(path, scope) : undefined; },
      get state() { return state; },
      emit: (event, data) => window.Luma.emit(event, data),
      on(event, fn) { const off = window.Luma.on(event, fn); later(off); return off; },
      every(ms, fn) { const id = setInterval(fn, ms); later(() => clearInterval(id)); },
      cleanup(fn) { later(fn); }
    });
    let refresh, last, ran = false;
    try { refresh = make(el, context); } catch (err) { console.error(err); stop(); return; }
    scope.items.push({
      el, stop,
      run() {
        if (typeof refresh !== "function") return;
        const value = path ? context.props : state;
        if (ran && Object.is(value, last)) return;
        ran = true;
        last = value;
        try { refresh(value); } catch (err) { console.error(err); }
      }
    });
  }

  const watched = [...Object.keys(kinds), "class", "each", "key", "as", "component", "props"].map(k => "data-luma-" + k);
  function signature(el) {
    let text = "";
    for (const name of watched) if (el.hasAttribute(name)) text += name + "=" + el.getAttribute(name) + "\n";
    return text;
  }
  function bindChildren(parent, scope) {
    const outer = [];
    for (const node of Array.from(parent.childNodes)) {
      // Binding a sibling can replace rows, which takes later nodes out of the page.
      if (node.parentNode !== parent) continue;
      if (starts.has(node)) { outer.push(scope); scope = starts.get(node); }
      else if (stops.has(node)) scope = outer.pop() || scope;
      else if (node.nodeType === 1) bind(node, scope);
    }
  }
  function bind(el, scope) {
    const now = signature(el), before = bound.get(el);
    if (before && (before.scope !== scope || before.signature !== now)) {
      // Moved to another row, or its attributes changed. Start again.
      const old = before.scope;
      const mine = old.items.filter(item => item.el === el);
      old.items = old.items.filter(item => item.el !== el);
      mine.forEach(drop);
      bound.delete(el);
    }
    if (!now || bound.has(el)) { if (el.tagName !== "TEMPLATE") bindChildren(el, scope); return; }
    bound.set(el, {scope, signature: now});
    if (el.tagName === "TEMPLATE") {
      if (el.hasAttribute("data-luma-each")) each(el, scope);
      return;
    }
    for (const kind of Object.keys(kinds)) {
      const name = "data-luma-" + kind;
      if (!el.hasAttribute(name)) continue;
      const path = parse(el, name, el.getAttribute(name));
      if (!path) continue;
      const property = kind === "disabled" ? kind : kind === "show" || kind === "hide" ? "hidden" : null, had = property && el[property];
      scope.items.push({el, kind, path, set: v => kinds[kind](el, v), stop: property && (() => { el[property] = had; })});
    }
    if (el.hasAttribute("data-luma-class")) {
      for (const part of el.getAttribute("data-luma-class").split(/\s+/).filter(Boolean)) {
        const at = part.indexOf(":"), path = at > 0 && parse(el, "data-luma-class", part.slice(0, at)), name = part.slice(at + 1);
        if (!path || !name) { console.error('data-luma-class expects name:class, got "' + part + '"'); continue; }
        const had = el.classList.contains(name);
        scope.items.push({el, path, set: v => el.classList.toggle(name, truthy(v)), stop: () => el.classList.toggle(name, had)});
      }
    }
    bindChildren(el, scope);
    if (el.hasAttribute("data-luma-component")) mount(el, scope);
  }
  // Call after adding elements by hand. It also cleans up after elements you removed.
  // Accepts an element, a fragment or the document.
  function scan(target = document) {
    const node = target.nodeType === 9 ? target.documentElement : target;
    if (!busy) sweep(root);
    busy++;
    try {
      const scope = nearest(node);
      if (node.nodeType === 11) bindChildren(node, scope);
      else bind(node, scope);
      if (!node.isConnected) update(root);
    } finally { busy--; }
    if (node.isConnected) update(root);
  }
  function component(name, make) {
    if (typeof name !== "string" || !/^[a-z][a-z0-9-]*$/.test(name) || typeof make !== "function") throw new Error("Expected a lowercase name and a function");
    if (components.has(name)) throw new Error("Component " + name + " is already registered");
    components.set(name, make);
  }

  function argument(el) {
    if (el.hasAttribute("data-luma-send")) {
      const path = parse(el, "data-luma-send", el.getAttribute("data-luma-send"));
      const value = path && lookup(path, nearest(el));
      return value === undefined ? {} : value;
    }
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
  document.addEventListener("focusout", e => {
    // Catch up on a value that arrived while this field was being edited.
    const el = e.target, entry = bound.get(el), scope = entry && entry.scope;
    const item = scope && scope.items.find(i => i.el === el && i.kind === "value");
    if (item) setTimeout(() => { if (el !== document.activeElement) item.set(lookup(item.path, scope)); }, 0);
  });
  window.Luma.on("state", next => { state = next; update(root); });
  window.LumaBind = Object.freeze({scan, component});
  const start = () => { state = window.Luma.getState(); scan(); };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start);
  else start();
})();
