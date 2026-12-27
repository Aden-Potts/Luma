// A small line-safe highlighter. Returns DOM nodes, so source text is never parsed as HTML.
window.LumaHighlight = (() => {
  "use strict";
  const words = "async|await|break|case|catch|class|const|continue|default|delete|do|else|false|finally|for|function|if|in|instanceof|let|new|null|of|return|static|switch|this|throw|true|try|typeof|undefined|var|void|while|local|then|elseif|end|nil|not|and|or|repeat|until";
  const rules = {
    js: new RegExp("(\\/\\*[^]*?(?:\\*\\/|$)|\\/\\/[^\\n]*)|(\"(?:\\\\.|[^\"\\\\\\n])*\"?|'(?:\\\\.|[^'\\\\\\n])*'?|`(?:\\\\.|[^`\\\\])*`?)|(\\b\\d[\\w.]*)|(\\b(?:" + words + ")\\b)", "g"),
    lua: new RegExp("(--[^\\n]*)|(\"(?:\\\\.|[^\"\\\\\\n])*\"?|'(?:\\\\.|[^'\\\\\\n])*'?)|(\\b\\d[\\w.]*)|(\\b(?:" + words + ")\\b)", "g"),
    css: /(\/\*[^]*?(?:\*\/|$))|("[^"\n]*"?|'[^'\n]*'?)|(#[0-9a-fA-F]{3,8}\b|-?\b\d[\w.%]*)|([\w-]+(?=\s*:[^{}]*[;}]))/g,
    html: /(<!--[^]*?(?:-->|$))|("[^"]*"|'[^'\n]*')|(&[#\w]+;)|([\w:-]+(?==))|(<\/?[\w-]+|\/?>)/g,
    json: /(\/\/[^\n]*)|("(?:\\.|[^"\\\n])*"?)|(-?\b\d[\w.+-]*)|(\b(?:true|false|null)\b)/g
  };
  const names = ["t-c", "t-s", "t-n", "t-k", "t-t"];
  return (source, kind) => {
    const out = document.createDocumentFragment();
    const rule = rules[kind];
    let last = 0;
    if (rule) {
      rule.lastIndex = 0;
      for (let m; (m = rule.exec(source));) {
        if (!m[0]) { rule.lastIndex++; continue; }
        if (m.index > last) out.append(source.slice(last, m.index));
        const span = document.createElement("span");
        span.className = names[m.slice(1).findIndex(g => g !== undefined)];
        span.textContent = m[0];
        out.append(span);
        last = m.index + m[0].length;
      }
    }
    out.append(source.slice(last) + "\n");
    return out;
  };
})();
