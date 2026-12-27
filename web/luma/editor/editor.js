(() => {
  "use strict";
  const $ = id => document.getElementById(id);
  const text = $("text"), paint = $("paint"), gutter = $("gutter"), files = $("files"), project = $("project");
  const PART = 12000, HIGHLIGHT_LIMIT = 60000;
  let projects = [], problems = [], serial = 0, open, wanted, dialog;
  const buffers = new Map();   // "project/file" -> {project, file, text, saved, hash, readonly, draft}
  const calls = new Map();

  // --- requests to the server, carried by client Lua in parts ------------------
  function call(op, args = {}) {
    return new Promise((resolve, reject) => {
      const id = ++serial, {text: body, ...rest} = args;
      const timer = setTimeout(() => { calls.delete(id); reject(new Error("The server did not answer")); }, 15000);
      calls.set(id, {resolve, reject, timer, parts: []});
      const parts = [];
      for (let i = 0; body !== undefined && i < body.length;) {
        let end = Math.min(body.length, i + PART);
        const c = body.charCodeAt(end - 1);
        if (end < body.length && c >= 0xd800 && c < 0xdc00) end--;
        parts.push(body.slice(i, end));
        i = end;
      }
      Luma.emit("begin", {id, op, args: rest, parts: parts.length});
      parts.forEach(part => Luma.emit("part", {id, part}));
    });
  }
  Luma.on("reply", r => {
    const c = calls.get(r.id);
    if (!c) return;
    if (r.part !== undefined) { c.parts.push(r.part); return; }
    clearTimeout(c.timer);
    calls.delete(r.id);
    if (r.error) c.reject(new Error(r.error));
    else {
      const data = r.data || {};
      if (c.parts.length) data.text = c.parts.join("");
      c.resolve(data);
    }
  });

  function status(message, kind) { $("status").textContent = message; $("status").className = kind || ""; }
  const key = (p, f) => p + "/" + f;
  const dirty = b => b && !b.readonly && b.text !== b.saved;
  const info = id => projects.find(p => p.id === id);

  // --- the code area -----------------------------------------------------------
  let frame;
  function draw() {
    if (frame) return;
    frame = requestAnimationFrame(() => {
      frame = null;
      const value = text.value, kind = open.file === "lua" ? "lua" : open.file.split(".").pop();
      const rich = value.length <= HIGHLIGHT_LIMIT;
      text.classList.toggle("plain", !rich);
      paint.textContent = "";
      if (rich) paint.appendChild(LumaHighlight(value, kind));
      const bad = new Set(problems.filter(p => p.file === path(open) && p.line).map(p => p.line));
      gutter.textContent = "";
      const count = value.split("\n").length;
      let run = "";
      for (let i = 1; i <= count; i++) {
        if (!bad.has(i)) { run += i + "\n"; continue; }
        const b = document.createElement("b");
        b.textContent = i + "\n";
        gutter.append(run, b);
        run = "";
      }
      gutter.append(run);
      scroll();
    });
  }
  function scroll() {
    paint.style.transform = "translate(" + -text.scrollLeft + "px," + -text.scrollTop + "px)";
    gutter.style.transform = "translateY(" + -text.scrollTop + "px)";
  }
  text.addEventListener("scroll", scroll);
  text.addEventListener("input", () => { open.text = text.value; draw(); refresh(); });
  text.addEventListener("keydown", e => {
    if (e.key === "Tab" && !e.ctrlKey && !text.readOnly) {
      e.preventDefault();
      const from = text.selectionStart, to = text.selectionEnd, start = text.value.lastIndexOf("\n", from - 1) + 1;
      if (from === to && !e.shiftKey) { document.execCommand("insertText", false, "  "); return; }
      const block = text.value.slice(start, to);
      const next = block.split("\n").map(l => e.shiftKey ? l.replace(/^ {1,2}|^\t/, "") : "  " + l).join("\n");
      if (next === block) return;
      text.setSelectionRange(start, to);
      document.execCommand("insertText", false, next);
      text.setSelectionRange(start, start + next.length);
    } else if (e.key === "Enter" && !text.readOnly) {
      const start = text.value.lastIndexOf("\n", text.selectionStart - 1) + 1;
      const indent = /^[ \t]*/.exec(text.value.slice(start, text.selectionStart))[0];
      if (!indent) return;
      e.preventDefault();
      document.execCommand("insertText", false, "\n" + indent);
    }
  });
  function path(b) { const p = info(b.project); return p && b.file !== "lua" ? p.root + "/" + b.file : ""; }
  function goto(line) {
    if (!line) return;
    const rows = text.value.split("\n");
    let at = 0;
    for (let i = 0; i < Math.min(line - 1, rows.length - 1); i++) at += rows[i].length + 1;
    text.focus();
    text.setSelectionRange(at, at + (rows[line - 1] || "").length);
    text.scrollTop = Math.max(0, (line - 6) * 19);
  }

  // --- projects and files ------------------------------------------------------
  function refresh() {
    const p = info(project.value);
    files.textContent = "";
    $("addfile").hidden = !p || !p.draft;
    if (p) for (const f of p.files.concat({name: "lua"})) {
      const b = document.createElement("button"), buffer = buffers.get(key(p.id, f.name));
      b.textContent = f.name === "lua" ? "Lua code to copy" : f.name;
      b.className = open && open.project === p.id && open.file === f.name ? "on" : "";
      const note = dirty(buffer) ? "unsaved" : f.draft ? "draft" : "";
      if (note) { const s = document.createElement("small"); s.textContent = note; b.appendChild(s); }
      b.onclick = () => show(p.id, f.name).catch(fail);
      files.appendChild(b);
    }
    $("save").disabled = !dirty(open);
    $("preview").disabled = !p;
    const entry = open && p && p.files.find(f => f.name === open.file);
    $("revert").hidden = !(entry && entry.draft && !p.draft);
    $("empty").hidden = !!open;
  }
  function list(data) {
    projects = Array.isArray(data.projects) ? data.projects : [];
    const old = project.value;
    project.textContent = "";
    for (const p of projects) project.add(new Option(p.id + (p.draft ? " (draft)" : ""), p.id));
    if (info(old)) project.value = old;
    const t = $("dialog-template");
    if (!t.options.length) for (const name of data.templates || []) t.add(new Option(name, name));
    refresh();
  }
  async function show(id, file, line) {
    wanted = key(id, file);
    let b = buffers.get(wanted);
    if (!b || !dirty(b)) {
      const data = await call("read", {project: id, file});
      const old = buffers.get(key(id, file));
      if (old && dirty(old)) b = old;
      else {
        b = {project: id, file, text: data.text || "", saved: data.text || "", hash: data.hash, readonly: data.readonly === true};
        buffers.set(key(id, file), b);
      }
      if (wanted !== key(id, file)) return;
    }
    project.value = id;
    open = b;
    text.disabled = false;
    text.readOnly = b.readonly || !!b.locked;
    text.value = b.text;
    text.scrollTop = text.scrollLeft = 0;
    text.setSelectionRange(0, 0);
    status(b.readonly ? "Copy this into your addon. It is made from this project's files." : "");
    draw();
    refresh();
    if (line) requestAnimationFrame(() => goto(line)); else text.focus();
  }
  async function choose(id) { const p = info(id); if (p) await show(id, p.files[0].name); }
  // retry holds the exact buffer and text whose overwrite was confirmed.
  async function save(retry) {
    const b = retry ? retry.buffer : open;
    if (!dirty(b)) return true;
    if (b.saving) return false;
    const body = retry ? retry.body : b.text;
    b.saving = true;
    status("Saving...");
    try {
      const data = await call("save", {project: b.project, file: b.file, text: body, base: retry ? retry.hash : b.hash});
      if (data.conflict) {
        if (!ask("overwrite " + key(b.project, b.file) + "\n" + data.conflict + body, "This file changed since you opened it. Press Save again to overwrite it.")) throw new Error("");
        b.saving = false;
        return await save({buffer: b, body, hash: data.conflict});
      }
      b.saved = body;
      b.hash = data.hash;
      Luma.emit("forget", {project: b.project});
      list(await call("list"));
      status("Saved " + b.file + ". Open windows are updating.", "good");
      return true;
    } catch (err) {
      fail(err);
      return false;
    } finally { b.saving = false; refresh(); }
  }
  // Two-step confirmation, because browser dialogs are not available in game.
  let asked, askedAt = 0, pendingMessage;
  function ask(what, message) {
    if (asked === what && Date.now() - askedAt < 8000) { asked = null; return true; }
    asked = what; askedAt = Date.now();
    pendingMessage = message;
    return false;
  }
  function fail(err) { status(pendingMessage || err.message, "bad"); pendingMessage = null; }
  async function preview() {
    if (!project.value) return;
    if (dirty(open) && !await save()) return;
    try {
      const data = await call("read", {project: project.value, file: "preview.json"});
      const r = await Luma.request("preview", {project: project.value, config: data.text});
      if (r && r.error) throw new Error(r.error);
      status("Preview open. Clicks that call Lua appear under Events.");
    } catch (err) { fail(err); }
  }

  // --- problems and events -----------------------------------------------------
  function drawProblems() {
    const box = $("problems");
    box.textContent = "";
    $("tab-problems").textContent = "Problems" + (problems.length ? " (" + problems.length + ")" : "");
    for (const p of problems) {
      const b = document.createElement("button"), where = document.createElement("em");
      b.className = p.kind;
      where.textContent = p.app + (p.file ? "  " + p.file + (p.line ? ":" + p.line : "") : "") + "  ";
      b.append(where, p.message + (p.count > 1 ? "  (x" + p.count + ")" : ""));
      const owner = projects.find(x => p.file && p.file.startsWith(x.root + "/") && x.files.some(f => x.root + "/" + f.name === p.file));
      b.disabled = !owner;
      if (owner) b.onclick = () => show(owner.id, p.file.slice(owner.root.length + 1), p.line).catch(fail);
      box.appendChild(b);
    }
    if (!problems.length) box.appendChild(Object.assign(document.createElement("div"), {textContent: "No problems reported."}));
    if (open) draw();
  }
  Luma.on("problems", data => { problems = Array.isArray(data) ? data : []; drawProblems(); });
  Luma.on("event", e => {
    const row = document.createElement("div"), name = document.createElement("em");
    name.textContent = e.app + "  " + e.name + "  ";
    row.append(name, e.data);
    $("events").appendChild(row);
    while ($("events").children.length > 100) $("events").firstChild.remove();
    $("events").scrollTop = 1e6;
  });
  function tab(name) {
    for (const n of ["problems", "events"]) { $(n).hidden = n !== name; $("tab-" + n).classList.toggle("on", n === name); }
  }
  $("tab-problems").onclick = () => tab("problems");
  $("tab-events").onclick = () => tab("events");
  $("clear").onclick = () => { $("events").textContent = ""; Luma.emit("clear"); };

  // --- dialogs and shortcuts ---------------------------------------------------
  function prompt2(kind) {
    dialog = kind;
    $("dialog-title").textContent = kind === "file" ? "Add a .css or .js file" : "New project";
    $("dialog-kind").hidden = kind === "file";
    $("dialog-error").textContent = "";
    $("dialog-name").value = "";
    $("shade").hidden = false;
    $("dialog-name").focus();
  }
  $("new").onclick = () => prompt2("project");
  $("addfile").onclick = () => prompt2("file");
  $("dialog-cancel").onclick = () => { $("shade").hidden = true; };
  $("dialog").addEventListener("submit", async e => {
    e.preventDefault();
    const name = $("dialog-name").value.trim(), target = project.value;
    $("dialog-ok").disabled = true;
    try {
      if (dialog === "file") {
        list(await call("add", {project: target, file: name}));
        await show(target, name);
      } else {
        list(await call("create", {project: name, template: $("dialog-template").value}));
        await choose(name);
        status("Created " + name + ". Press Preview to see it.", "good");
      }
      $("shade").hidden = true;
    } catch (err) { $("dialog-error").textContent = err.message; }
    finally { $("dialog-ok").disabled = false; }
  });
  project.onchange = () => choose(project.value).catch(fail);
  $("save").onclick = () => save();
  $("preview").onclick = preview;
  $("revert").onclick = async () => {
    const b = open;
    if (b.saving) return;
    if (!ask("revert " + key(b.project, b.file), "Press Revert again to drop this draft.")) { fail(new Error("")); return; }
    b.saving = b.locked = true;
    text.readOnly = true;
    try {
      const data = await call("revert", {project: b.project, file: b.file, base: b.hash});
      Object.assign(b, {text: data.text, saved: data.text, hash: data.hash});
      list(await call("list"));
      if (open === b) { text.value = b.text; draw(); }
      refresh();
      status("Back to the file on disk.", "good");
    } catch (err) { fail(err); }
    finally { b.saving = b.locked = false; text.readOnly = open.readonly || !!open.locked; }
  };
  function leave() {
    if (Array.from(buffers.values()).some(dirty) && !ask("close", "You have unsaved changes. Close again to discard them.")) { fail(new Error("")); return; }
    Luma.close();
  }
  $("close").onclick = leave;
  document.addEventListener("keydown", e => {
    if (e.key === "Escape") {
      e.preventDefault();
      if (!$("shade").hidden) $("shade").hidden = true;
    } else if (e.ctrlKey && e.key.toLowerCase() === "s") { e.preventDefault(); save(); }
    else if (e.key === "F5") { e.preventDefault(); preview(); }
  }, true);

  Luma.on("goto", async data => {
    try {
      list(await call("list"));
      const id = info(data.project) ? data.project : projects.length && !open ? projects[0].id : null;
      if (data.project && !info(data.project)) status("There is no project called " + data.project, "bad");
      if (id) await choose(id);
    } catch (err) { fail(err); }
  });
  drawProblems();
  refresh();
})();
