// Bookmarks from before the split still point at chapters on the root page.
function followChapter() {
  if (location.hash && !document.getElementById(location.hash.slice(1))) {
    location.replace("guide/" + location.search + location.hash);
  }
}
followChapter();
window.addEventListener("hashchange", followChapter);

if (navigator.clipboard) {
  for (const code of document.querySelectorAll('main pre > code[data-lang="shellscript"]')) {
    const pre = code.parentElement;
    const group = document.createElement("div");
    group.className = "commands";
    pre.before(group);
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = "Copy";
    button.setAttribute("aria-live", "polite");
    group.append(pre, button);
    button.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(code.textContent.trimEnd());
        button.textContent = "Copied";
      } catch {
        window.getSelection().selectAllChildren(code);
        button.textContent = "Selected";
      }
      setTimeout(() => {
        button.textContent = "Copy";
      }, 2000);
    });
  }
}
