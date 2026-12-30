"use strict";

// Ctrl+Enter runs the program, Tab indents. Escape followed by Tab leaves the editor.
(() => {
  const source = document.getElementById("source");
  if (!source) {
    return;
  }

  let leaveOnTab = false;
  source.addEventListener("keydown", (event) => {
    if (event.key === "Enter" && (event.ctrlKey || event.metaKey)) {
      event.preventDefault();
      document.getElementById("run").click();
    } else if (event.key === "Escape") {
      leaveOnTab = true;
      return;
    } else if (event.key === "Tab" && !event.shiftKey && !leaveOnTab) {
      event.preventDefault();
      source.setRangeText("    ", source.selectionStart, source.selectionEnd, "end");
    }
    leaveOnTab = false;
  });

  // Messages link to the line they are about
  document.addEventListener("click", (event) => {
    const link = event.target.closest("[data-line]");
    if (!link) {
      return;
    }
    const lines = source.value.split("\n");
    const line = Math.min(Number(link.dataset.line), lines.length);
    const start = lines.slice(0, line - 1).join("\n").length + (line > 1 ? 1 : 0);
    source.focus();
    source.setSelectionRange(start, start + lines[line - 1].length);
  });
})();

// Without this, a lost connection would look like a button that does nothing
for (const name of ["htmx:sendError", "htmx:responseError"]) {
  document.addEventListener(name, () => {
    const target = document.getElementById("result");
    if (target) {
      target.innerHTML = '<div class="alert alert-danger" role="alert">The server did not answer correctly. Please try again.</div>';
    }
  });
}
