// The API page's progressive enhancement. The page is complete without it:
// every fold is a native details, and every link is an anchor. This file adds
// a collapse-all toggle, opens the folds around a linked symbol, and filters
// the symbol list as you type.

const api = document.querySelector(".dx-api");
const nav = document.querySelector(".dx-nav");

// Match the linked member to its root entry. Scroll only the index, not the page.
function markRoot(target) {
  nav.querySelector("[aria-current]")?.removeAttribute("aria-current");
  const index = nav.querySelector(".dx-index");
  const desktop = !index.hidden && matchMedia("(min-width: 56rem)").matches;
  if (desktop && target?.classList.contains("dx-category")) {
    const group = index.querySelector(`[data-category="${CSS.escape(target.id)}"]`);
    group.open = true;
    index.scrollTop += group.getBoundingClientRect().top - index.getBoundingClientRect().top;
    return;
  }
  const root = target?.closest(".dx-api > section");
  if (!root) return;
  const link = index.querySelector(`a[href="#${CSS.escape(root.id)}"]`);
  if (!link) return;
  link.setAttribute("aria-current", "location");
  if (!desktop) return;
  const group = link.closest("details");
  group.open = true;
  const offset = link.getBoundingClientRect().top - index.getBoundingClientRect().top;
  if (
    offset < group.querySelector("summary").offsetHeight ||
    offset + link.offsetHeight > index.clientHeight
  ) {
    index.scrollTop += offset - index.clientHeight / 2;
  }
}

function reveal() {
  const target = document.getElementById(hashId());
  markRoot(target);
  if (!target) return;
  for (let el = target.parentElement; el; el = el.parentElement) {
    if (el.tagName === "DETAILS") el.open = true;
  }
  if (target.classList.contains("dx-type")) target.querySelector("details").open = true;
  target.scrollIntoView();
}

function hashId() {
  return decodeURIComponent(location.hash.slice(1));
}

function addToggle() {
  const types = api.querySelectorAll(".dx-type > details, .dx-variants");
  if (types.length === 0) return;
  const button = document.createElement("button");
  button.type = "button";
  button.className = "dx-toggle";
  const label = () => {
    const anyOpen = api.querySelector(".dx-d0 > details[open]") !== null;
    button.textContent = anyOpen ? "Collapse all" : "Expand all";
    return anyOpen;
  };
  label();
  button.addEventListener("click", () => {
    const open = !label();
    for (const d of types) d.open = open;
    label();
  });
  api.querySelector(".dx-title").before(button);
  // A bulk change fires one event per type. Update the button once per frame.
  let frame;
  api.addEventListener(
    "toggle",
    () => {
      cancelAnimationFrame(frame);
      frame = requestAnimationFrame(label);
    },
    true,
  );
}

function addFilter() {
  const list = nav.querySelector(".dx-index");
  const pkg = api.dataset.package;
  const prefix = pkg + ".";
  const index = [...api.querySelectorAll("[id]")]
    .filter((el) => el.id.startsWith(prefix))
    .map((el) => {
      const fqn = el.id.slice(prefix.length);
      return { id: el.id, fqn, lower: fqn.toLowerCase(), name: fqn.split(".").pop().toLowerCase() };
    });

  const input = document.createElement("input");
  input.type = "search";
  input.className = "dx-filter";
  input.placeholder = "Filter symbols  /";
  input.setAttribute("aria-label", "Filter symbols");
  const results = document.createElement("ul");
  results.className = "dx-results";
  results.hidden = true;
  nav.prepend(input);
  list.after(results);

  // A name that starts with the query ranks first, then a name that holds it,
  // then any path that holds it. Shorter paths win a tie.
  function rank(entry, q) {
    if (entry.name.startsWith(q)) return 0;
    if (entry.name.includes(q)) return 1;
    if (entry.lower.includes(q)) return 2;
    return -1;
  }

  function render() {
    const q = input.value.trim().toLowerCase();
    list.hidden = q !== "";
    results.hidden = q === "";
    if (q === "") {
      markRoot(document.getElementById(hashId()));
      return;
    }
    const hits = index
      .map((entry) => ({ entry, r: rank(entry, q) }))
      .filter((h) => h.r >= 0)
      .sort((a, b) => a.r - b.r || a.entry.fqn.length - b.entry.fqn.length)
      .slice(0, 60);
    results.replaceChildren(
      ...hits.map(({ entry }) => {
        const li = document.createElement("li");
        const a = document.createElement("a");
        a.href = "#" + entry.id;
        const dot = entry.fqn.lastIndexOf(".");
        const path = document.createElement("span");
        path.className = "dx-path";
        path.textContent = dot < 0 ? "" : entry.fqn.slice(0, dot + 1);
        a.append(path, entry.fqn.slice(dot + 1));
        li.append(a);
        return li;
      }),
    );
    if (hits.length === 0) {
      const li = document.createElement("li");
      li.className = "dx-none";
      li.textContent = "No match.";
      results.append(li);
    }
  }

  input.addEventListener("input", render);
  input.addEventListener("keydown", (event) => {
    if (event.key === "Escape") {
      input.value = "";
      render();
      input.blur();
    } else if (event.key === "Enter") {
      const first = results.querySelector("a");
      if (first) first.click();
    }
  });
  document.addEventListener("keydown", (event) => {
    const typing = event.target.closest("input, textarea, [contenteditable]");
    if (event.key === "/" && !typing && !event.ctrlKey && !event.metaKey && !event.altKey) {
      event.preventDefault();
      input.focus();
      input.select();
    }
  });
}

if (api && nav) {
  if (matchMedia("(max-width: 55.99rem)").matches) {
    for (const group of nav.querySelectorAll("details")) group.open = false;
  }
  // A pinned summary can be many screens below its natural position. Bring
  // that position under the pointer before the native disclosure closes.
  api.addEventListener("click", (event) => {
    const summary = event.target.closest(".dx-d0 > details[open] > summary");
    if (!summary || event.target.closest("a")) return;
    const top = summary.parentElement.getBoundingClientRect().top;
    const offset = top - summary.getBoundingClientRect().top;
    if (offset < 0) window.scrollBy(0, offset);
  });
  addToggle();
  addFilter();
  window.addEventListener("hashchange", reveal);
  // A second visit to the same fragment fires no hashchange.
  document.addEventListener("click", (event) => {
    const link = event.target.closest(".dx-nav a, .dx-name, .dx-contents a");
    if (link && link.hash === location.hash) reveal();
  });
  reveal();
}
