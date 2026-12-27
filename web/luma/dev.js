// Developer mode only. Loaded before every other script in the page.
(() => {
  "use strict";
  const map = window.__lumaMap || {files:{}, entry:"", shift:0};
  // A page written into a warm browser counts lines per script. A page that was
  // navigated to counts lines in the whole document.
  const relative = /<anonymous>:\d+:\d+/.test((new Error("x").stack || "").split("\n")[1] || "");
  let report, reports = 0, box, jquery;
  const early = [], seen = new Map(), unheard = new Set();

  function jqueryLines() {
    if (jquery === undefined) {
      const tag = document.querySelector("script[data-luma-jquery]");
      jquery = tag ? tag.textContent.split("\n").length - 1 : 0;
    }
    return jquery;
  }
  function locate(file, line) {
    line = Number(line) || 0;
    const start = map.files[file];
    if (start) {
      const at = relative ? line - 1 : line - start - jqueryLines() + 1;
      return {file, line: at > 0 ? at : undefined};
    }
    // Inline code in the entry file. Its line is only known for navigated pages.
    if (relative || !line) return {file: map.entry};
    const at = line - map.shift;
    return {file: map.entry, line: at > 0 ? at : undefined};
  }
  // First frame outside Luma's own files.
  function fromStack(stack) {
    let first;
    for (const row of String(stack || "").split("\n").slice(0, 30)) {
      const m = /(web\/[a-z0-9_.\/-]+\.js):(\d+):(\d+)/.exec(row);
      if (!m || !map.files[m[1]]) continue;
      const at = locate(m[1], m[2]);
      if (!m[1].startsWith("web/luma/")) return at;
      first = first || at;
    }
    return first;
  }
  function text(value) {
    if (value instanceof Error) return value.message || String(value);
    if (typeof value === "string") return value;
    try { return JSON.stringify(value) || String(value); } catch (_) { return String(value); }
  }
  function show(item) {
    if (!document.body) { addEventListener("DOMContentLoaded", () => show(item), {once:true}); return; }
    if (!box) {
      const host = document.createElement("div");
      host.style.cssText = "position:fixed;left:0;right:0;bottom:0;z-index:2147483647";
      const root = host.attachShadow({mode:"closed"});
      const css = document.createElement("style");
      css.textContent = "div{box-sizing:border-box}.b{max-height:45vh;overflow:auto;background:#2a1215;color:#ffd9d9;font:12px Consolas,monospace;border-top:2px solid #ff5c5c;padding:6px 30px 6px 10px;position:relative}.r{padding:2px 0;white-space:pre-wrap;word-break:break-word}.f{color:#ff9d9d}button{position:absolute;right:4px;top:4px;border:0;background:none;color:#ffd9d9;font:16px sans-serif;cursor:pointer}";
      box = document.createElement("div");
      box.className = "b";
      const close = document.createElement("button");
      close.textContent = "\u00d7";
      close.title = "Dismiss";
      close.onclick = () => { host.remove(); box = null; };
      box.appendChild(close);
      root.append(css, box);
      document.body.appendChild(host);
    }
    const row = document.createElement("div");
    row.className = "r";
    if (item.file) {
      const where = document.createElement("span");
      where.className = "f";
      where.textContent = item.file + (item.line ? ":" + item.line : "") + "  ";
      row.appendChild(where);
    }
    row.append(item.message);
    box.appendChild(row);
    while (box.children.length > 9) box.children[1].remove();
  }
  function add(kind, message, at) {
    const item = {kind, message: String(message).slice(0, 1000)};
    if (at && at.file) item.file = at.file;
    if (at && at.line) item.line = at.line;
    const key = kind + item.message + item.file + item.line;
    const count = (seen.get(key) || 0) + 1;
    if (seen.size < 200) seen.set(key, count);
    if (count > 1 || reports >= 50) return;
    reports++;
    if (kind !== "warning") show(item);
    if (!report) early.push(item);
    else try { report(item); } catch (_) {}
  }
  addEventListener("error", e => {
    if (!e.message) return;
    const file = /web\/[a-z0-9_.\/-]+\.js$/.exec(e.filename || "");
    add("error", e.message.replace(/^Uncaught /, ""),
      file && !file[0].startsWith("web/luma/") ? locate(file[0], e.lineno) : fromStack(e.error && e.error.stack) || locate("", e.lineno));
  });
  addEventListener("unhandledrejection", e => {
    add("rejection", "Unhandled promise: " + text(e.reason), fromStack(e.reason && e.reason.stack));
  });
  const original = console.error;
  console.error = function (...args) {
    original.apply(console, args);
    const err = args.find(a => a instanceof Error);
    add("error", args.filter(a => a !== "[Luma]").map(text).join(" "), fromStack((err || new Error("x")).stack));
  };
  document.addEventListener("securitypolicyviolation", e => {
    add("error", "Blocked by Luma's page policy: " + e.violatedDirective + " " + (e.blockedURI || "inline") +
      ". Pages cannot load remote or linked files. List them in Luma.Register.", {file: map.entry});
  });
  window.__lumaDev = {
    connect(fn) {
      report = fn;
      for (const item of early.splice(0)) try { fn(item); } catch (_) {}
    },
    unheard(name) {
      if (unheard.size > 50 || unheard.has(name)) return;
      unheard.add(name);
      add("warning", 'Lua sent "' + name + '" but the page has no Luma.on("' + name + '") listener');
    },
    receive(name, data) {
      if (name === "luma:style") {
        for (const tag of document.querySelectorAll("style[data-luma-file]"))
          if (tag.getAttribute("data-luma-file") === data.file) tag.textContent = data.css;
      } else if (name === "luma:problem") show(data);
    }
  };
})();
