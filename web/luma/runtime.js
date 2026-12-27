(() => {
  "use strict";
  const listeners = new Map(), pending = new Map(), queue = [];
  const encoder = typeof TextEncoder !== "undefined" && new TextEncoder();
  const valid = name => typeof name === "string" && /^[A-Za-z][\w:.-]{0,63}$/.test(name)
    && !name.startsWith("luma:");
  let connected = false, serial = 0, state = Object.freeze({});
  let port;
  function transmit(packet) {
    if (port) port.postMessage(packet);
    else window.lumaNative.send(packet);
  }
  // Opaque-origin sandbox. Accept a single port from this frame's parent.
  if (window.parent && window.parent !== window && window.name === "luma-view") {
    function connect(e) {
      if (e.source !== window.parent || e.data !== "luma-port" || e.ports.length !== 1 || port) return;
      window.removeEventListener("message", connect);
      port = e.ports[0];
      port.onmessage = event => receive(event.data);
      document.addEventListener("mousedown", () => port.postMessage(null), true);
      window.Luma._connect();
    }
    window.addEventListener("message", connect);
  }
  function publish(name, data) {
    const group = listeners.get(name);
    if (!group) return;
    for (const fn of Array.from(group)) {
      try { fn(data); } catch (err) { console.error("[Luma]", err); }
    }
  }
  function on(name, fn) {
    if (!valid(name) || typeof fn !== "function") throw new Error("Invalid listener");
    if (!listeners.has(name)) listeners.set(name, new Set());
    const set = listeners.get(name);
    set.add(fn);
    return () => {
      set.delete(fn);
      if (!set.size && listeners.get(name) === set) listeners.delete(name);
    };
  }
  function send(name, data, id = 0) {
    const packet = JSON.stringify({ name, data, id });
    if (packet.length > 65536 || (packet.length > 21845 &&
        (encoder ? encoder.encode(packet).length : unescape(encodeURIComponent(packet)).length) > 65536)) {
      throw new Error("Luma event too large");
    }
    if (connected) transmit(packet);
    else if (queue.length < 64) queue.push({packet, id});
    else throw new Error("Luma startup queue full");
  }
  function event(name, data, id) {
    if (!valid(name)) throw new Error("Invalid Luma event");
    send(name, data, id);
  }
  function receive(packet) {
    if (packet.id) {
      const item = pending.get(packet.id);
      if (!item) return;
      clearTimeout(item.timeout);
      pending.delete(packet.id);
      if (packet.error) item.reject(new Error(packet.error));
      else item.resolve(packet.data);
      return;
    }
    const {name, data} = packet;
    if (name === "luma:batch") {
      for (const entry of data) receive(entry);
    } else if (name === "state" || name === "luma:patch") {
      const full = name === "state";
      const next = Object.assign(Object.create(null), full ? data : state, full ? null : data.set);
      if (!full) for (const key of data.remove || []) delete next[key];
      state = Object.freeze(next);
      publish("state", state);
      if (!full) publish("patch", data);
    } else publish(name, data);
  }
  window.Luma = Object.freeze({
    on,
    getState() { return state; },
    watch(key, fn) {
      if (typeof key !== "string" || typeof fn !== "function") throw new Error("Invalid watch");
      let value = state[key];
      const off = on("state", next => {
        if (Object.is(next[key], value)) return;
        const previous = value;
        value = next[key];
        fn(value, previous);
      });
      if (value !== undefined) {
        try { fn(value, undefined); } catch (err) { off(); throw err; }
      }
      return off;
    },
    emit(name, data = {}) { event(name, data); },
    batch(events) {
      if (!Array.isArray(events) || events.length < 1 || events.length > 64) throw new Error("Invalid batch size");
      const clean = [];
      for (const e of events) {
        if (!e || !valid(e.name)) throw new Error("Invalid batch event");
        clean.push({name:e.name, data:e.data});
      }
      send("luma:batch", clean);
    },
    request(name, data = {}) {
      return new Promise((resolve, reject) => {
        if (pending.size >= 64) return reject(new Error("Too many pending requests"));
        do { serial = serial % 2147483647 + 1; } while (pending.has(serial));
        const id = serial;
        const timeout = setTimeout(() => {
          pending.delete(id);
          reject(new Error("Luma request timed out"));
        }, 10000);
        pending.set(id, { resolve, reject, timeout });
        try { event(name, data, id); }
        catch (err) { clearTimeout(timeout); pending.delete(id); reject(err); }
      });
    },
    async eachPage(name, consume, options = {}) {
      const {limit=100, filter, signal, maxPages=256} = options;
      if (!valid(name) || typeof consume !== "function" || !Number.isInteger(limit) ||
          limit < 1 || limit > 256 || !Number.isInteger(maxPages) || maxPages < 1 || maxPages > 4096)
        throw new Error("Invalid paging options");
      const check = () => { if (signal && signal.aborted) throw new Error("Paging cancelled"); };
      let offset=0;
      for (let i=0; i<maxPages; i++) {
        check();
        const page=await window.Luma.request(name,{offset,limit,filter});
        check();
        if (page && page.failure) throw new Error(page.failure);
        if (!page || page.offset!==offset || typeof page.done!=="boolean")
          throw new Error("Invalid page response");
        const rows=page.rows===undefined ? [] : page.rows;
        if (!Array.isArray(rows) || rows.length>limit || (!rows.length && !page.done))
          throw new Error("Invalid page rows");
        const stop=rows.length && (await consume(rows,offset))===false;
        offset+=rows.length;
        if (stop || page.done) return offset;
      }
      throw new Error("Page limit exceeded");
    },
    close() { send("luma:close", {}); },
    _connect() {
      if (connected) return;
      connected = true;
      send("luma:ready", {});
      for (const item of queue.splice(0)) {
        if (!item.id || pending.has(item.id)) transmit(item.packet);
      }
      publish("ready");
    },
    _receive:receive
  });
  document.addEventListener("keydown", e => {
    if (e.key === "Escape" && !e.defaultPrevented) Luma.close();
  });
  document.addEventListener("mousedown", e => {
    if (e.button !== 0 || e.defaultPrevented || !e.target.closest ||
        e.target.closest("button,input,textarea,a,select,[contenteditable]")) return;
    if (e.target.closest("[data-luma-resize]")) send("luma:resize", {});
    else if (e.target.closest("[data-luma-drag]")) send("luma:drag", {});
  });
  document.addEventListener("click", e => {
    if (e.target.closest && e.target.closest("a[href]")) e.preventDefault();
  });
})();
