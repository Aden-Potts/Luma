// Small helpers for luma.ui. Everything else in the library is plain CSS.
(() => {
  "use strict";
  let stack;
  // LumaUI.toast("Saved", "good")   kinds: good, bad, warn or none
  function toast(message, kind, ms = 3000) {
    if (!stack) {
      stack = document.createElement("div");
      stack.className = "lu-toasts";
      document.body.appendChild(stack);
    }
    const el = document.createElement("div");
    el.className = "lu-toast" + (["good", "bad", "warn"].includes(kind) ? " lu-" + kind : "");
    el.textContent = String(message);
    stack.appendChild(el);
    while (stack.children.length > 4) stack.firstChild.remove();
    setTimeout(() => el.remove(), ms);
  }
  // <button data-lu-tab="stats">  switches to  <section data-lu-panel="stats">
  function select(tab) {
    const scope = tab.closest(".lu-tabbed") || document;
    const name = tab.getAttribute("data-lu-tab");
    for (const t of scope.querySelectorAll("[data-lu-tab]")) t.classList.toggle("lu-active", t === tab);
    for (const p of scope.querySelectorAll("[data-lu-panel]")) p.hidden = p.getAttribute("data-lu-panel") !== name;
  }
  document.addEventListener("click", e => {
    const tab = e.target.closest && e.target.closest("[data-lu-tab]");
    if (tab) select(tab);
  });
  for (const tab of document.querySelectorAll("[data-lu-tab].lu-active")) select(tab);
  // LumaUI.animate(element, "pop")   effects: fade, up, down, left, right, pop, shake
  // Returns a promise, so you can wait for the end: await LumaUI.animate(row, "fade", {out: true})
  const effects = {
    fade: [{opacity: 0}, {opacity: 1}],
    up: [{opacity: 0, transform: "translateY(14px)"}, {opacity: 1, transform: "none"}],
    down: [{opacity: 0, transform: "translateY(-14px)"}, {opacity: 1, transform: "none"}],
    left: [{opacity: 0, transform: "translateX(18px)"}, {opacity: 1, transform: "none"}],
    right: [{opacity: 0, transform: "translateX(-18px)"}, {opacity: 1, transform: "none"}],
    pop: [{opacity: 0, transform: "scale(.94)"}, {opacity: 1, transform: "none"}],
    shake: [{transform: "none"}, {transform: "translateX(-6px)"}, {transform: "translateX(6px)"}, {transform: "translateX(-3px)"}, {transform: "none"}]
  };
  function animate(el, name, {ms = 160, delay = 0, out = false} = {}) {
    if (!Object.prototype.hasOwnProperty.call(effects, name)) throw new Error("Unknown animation " + name);
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) return Promise.resolve();
    const run = el.animate(effects[name], {duration: ms, delay, easing: "ease-out", direction: out ? "reverse" : "normal", fill: out ? "both" : "backwards"});
    return run.finished.then(() => {}, () => {});
  }
  // data-lu-enter="up" plays when an element first appears, also in lists.
  // Each element plays once. At most 40 play at once, so a long list appears immediately.
  const played = new WeakSet();
  function enter(nodes) {
    const list = [];
    const add = el => { if (!played.has(el)) { played.add(el); list.push(el); } };
    for (const node of nodes) {
      if (node.nodeType !== 1) continue;
      if (node.hasAttribute("data-lu-enter")) add(node);
      node.querySelectorAll("[data-lu-enter]").forEach(add);
    }
    for (const el of list.slice(0, 40)) {
      const name = el.getAttribute("data-lu-enter");
      if (Object.prototype.hasOwnProperty.call(effects, name)) animate(el, name);
      else console.error("Unknown animation " + name);
    }
  }
  if (document.querySelector("[data-lu-enter]") || Array.from(document.querySelectorAll("template")).some(t => t.innerHTML.includes("data-lu-enter"))) {
    enter([document.body]);
    new MutationObserver(changes => enter(changes.flatMap(c => Array.from(c.addedNodes)))).observe(document.body, {childList: true, subtree: true});
  }
  window.LumaUI = Object.freeze({toast, select, animate});
})();
