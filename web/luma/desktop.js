(() => {
  "use strict";
  const views = new Map();
  let top = 0, active;
  // GMod also exposes the callback object inside subframes. Only the shell
  // knows this per-host value. Register it once before mounting any frames.
  const random = crypto.getRandomValues(new Uint8Array(24));
  const capability = Array.from(random, b => ("0" + b.toString(16)).slice(-2)).join("");
  function send(id, value) {
    window.lumaDesktop.send(id, value, capability);
  }
  function drop(id) {
    const v = views.get(id);
    if (!v) return;
    views.delete(id);
    if (v.port) v.port.close();
    if (v.frame) v.frame.remove();
    if (active === v) restoreFocus();
  }
  function focus(v) {
    if (!v.input || !v.visible) return;
    active = v;
    // Raising the top frame again would repaint the shell for nothing.
    if (!top || Number(v.frame.style.zIndex) !== top) v.frame.style.zIndex = String(++top);
    if (document.activeElement !== v.frame) v.frame.focus();
  }
  function restoreFocus() {
    active = undefined;
    let best;
    for (const item of views.values()) {
      if (!item.visible || !item.input) continue;
      if (!best || Number(item.frame.style.zIndex) > Number(best.frame.style.zIndex)) best = item;
    }
    if (best) focus(best);
  }
  function layout(v, p) {
    const s = v.frame.style;
    s.left = p.x + "px";
    s.top = p.y + "px";
    s.width = p.w + "px";
    s.height = p.h + "px";
    v.visible = p.visible;
    v.ahead = p.ahead === true;
    v.input = p.input;
    // Hidden frames keep their layout. A lingering frame also stays drawn while
    // the whole browser is hidden, and Lua hides it before showing another view.
    s.visibility = v.visible || p.linger === true ? "visible" : "hidden";
    s.pointerEvents = v.input ? "auto" : "none";
    v.frame.tabIndex = v.input ? 0 : -1;
    if (active === v && (!v.visible || !v.input)) {
      v.frame.blur();
      restoreFocus();
    } else if (p.focus) focus(v);
  }
  function mount(id, v, p) {
    const frame = v.frame = document.createElement("iframe");
    frame.setAttribute("sandbox", "allow-scripts");
    frame.name = "luma-view";
    frame.onload = () => {
      if (views.get(id) !== v) return;
      if (v.port) {
        drop(id);
        send(id, "navigation");
        return;
      }
      const channel = new MessageChannel();
      v.port = channel.port1;
      v.port.onmessage = e => {
        if (views.get(id) !== v || !(v.visible || v.ahead)) return;
        if (e.data === null) { focus(v); return; }
        if (typeof e.data === "string" && e.data.length <= 65536) send(id, e.data);
      };
      frame.contentWindow.postMessage("luma-port", "*", [channel.port2]);
    };
    frame.srcdoc = v.parts.join("");
    v.parts = null;
    document.body.appendChild(frame);
    layout(v, p);
  }
  document.addEventListener("keydown", e => {
    if (e.key !== "Escape") return;
    e.stopImmediatePropagation();
    if (active && active.port) send(active.id, JSON.stringify({name:"luma:close", id:0}));
  }, true);
  window.LumaDesktop = Object.freeze({
    start() { send("shell", "ready"); },
    apply(id, op, data) {
      if (op === "drop") return drop(id);
      if (op === "begin") {
        drop(id);
        views.set(id, {id, parts:[]});
        return;
      }
      const v = views.get(id);
      if (!v) return;
      if (op === "chunk" && v.parts) v.parts.push(data);
      else if (op === "mount" && v.parts) mount(id, v, data);
      else if (op === "layout" && v.frame) layout(v, data);
      else if (op === "packet" && v.port) v.port.postMessage(data);
    }
  });
})();
