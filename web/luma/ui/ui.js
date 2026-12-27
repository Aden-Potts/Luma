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
  window.LumaUI = Object.freeze({toast, select});
})();
