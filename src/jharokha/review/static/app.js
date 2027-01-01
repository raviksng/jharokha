const paths = {
  photo: "M3 4h18v16H3z M3 17l6-6 4 4 3-3 5 5 M16 8h.1",
  queue: "M3 5h18v15H3z M3 14h5l2 3h4l2-3h5",
  people:
    "M15 21v-2a6 5 0 0 0-12 0v2 M9 11a4 4 0 1 0 0-8 4 4 0 1 0 0 8 M16 4q6 4 0 7 M18 15q4 1 3 6",
  album: "M4 5h16v16H4z M8 2h8 M8 5v16",
  report: "M4 20v-7 M11 20V4 M18 20V9",
  lock: "M5 10h14v11H5z M8 10V7a4 4 0 0 1 8 0v3 M12 15v2",
  home: "M3 11l9-8 9 8v10h-6v-7H9v7H3z",
  heart: "M12 21L4 13C-3 5 7 0 12 7C17 0 27 5 20 13Z",
  eye: "M3 3l18 18M9 5Q17 3 22 12l-3 4M6 6l-4 6q6 10 15 6 M10 10q-2 6 4 4",
  star: "M12 2l3 7 7 1-5 5 1 7-6-4-6 4 1-7-5-5 7-1z",
  x: "M6 6l12 12M6 18L18 6",
  prev: "M15 5l-7 7 7 7",
  next: "M9 5l7 7-7 7",
  expand: "M4 9V4h5M15 4h5v5M4 15v5h5M15 20h5v-5",
  check: "M4 12l5 5L20 6",
  undo: "M8 4l-6 6 6 6M2 10h12q8 0 7 10",
  keys: "M2 5h20v14H2z M6 9h.2M10 9h.2M14 9h.2M18 9h.2M6 12h.2M10 12h.2M14 12h.2M18 12h.2M8 15h8",
  shield: "M12 2l8 3v7q0 6-8 10-8-4-8-10V5z M8 12l3 3 5-6",
};
const icon = (k) =>
  '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="' +
  paths[k] +
  '"/></svg>';
const logo =
  '<svg viewBox="0 0 34 42" aria-hidden="true"><path fill="#18594c" d="M1 41V18Q1 7 17 1q16 6 16 17v23z"/><path fill="none" stroke="#faf9ef" stroke-width="1.5" d="M6 41V19q0-8 11-13 11 5 11 13v22M6 29q13-1 22 10M6 37q10-10 22-10"/><circle cx="17" cy="19" r="5" fill="#edb768"/></svg>';
const $ = (q) => document.querySelector(q),
  dlg = $("dialog"),
  esc = (v) =>
    String(v)
      .replaceAll("&", "&amp;")
      .replaceAll("<", "&lt;")
      .replaceAll(">", "&gt;")
      .replaceAll('"', "&quot;");
const pages = [
    "Lightbox",
    "Review queue",
    "People",
    "Albums",
    "Report & costs",
    "Gallery",
    "Search",
    "Frames",
  ],
  icons = ["photo", "queue", "people", "album", "report", "photo"],
  tiers = ["everyone", "just_us", "never"],
  titles = ["Everyone", "Just us", "Never"];
let s,
  page = 0,
  pos = 0,
  album = 0,
  hidden = false,
  busy = false,
  timer,
  drag,
  focusId,
  sortBy = "quality",
  filter = "All";
const btn = (act, label, cls = "btn", attr = "") =>
  `<button data-act="${act}" class="${cls}" ${attr}>${label}</button>`;
const square = (act, k, title) =>
  btn(act, icon(k), "btn square", `aria-label="${title}" title="${title}"`);
const img = (p, full = false) =>
  `<img src="/photo/${p.id}${full ? "" : "?small=1"}" loading="lazy" alt="${esc(p.title)}">`;
const item = (id) => s.items.find((p) => p.id === id),
  list = () => s.items.filter((p) => page !== 1 || (p.flag && !s.labels[p.id]));
function toast(msg) {
  let t = $("#toast");
  t.textContent = msg;
  t.hidden = false;
  clearTimeout(timer);
  timer = setTimeout(() => (t.hidden = true), 2600);
}
function modal(html, zoom = false) {
  dlg.className = zoom ? "zoom" : "";
  dlg.innerHTML = html;
  dlg.showModal();
  dlg.querySelector("input")?.focus();
}
const wordmark = `<div class="brand">${logo}<span>Jharokha</span></div>`;

function owner() {
  modal(
    `${wordmark}<h2>Who’s reviewing?</h2><p>${s.personal ? s.items.length + " private photos are ready." : "Your private lightbox is ready."} Choose a profile to begin.</p><div class="flex grow">${["Ravi", "Sam"].map((n) => btn("owner:" + n, n, "btn primary")).join("")}</div>`,
  );
}
dlg.oncancel = (e) => {
  if (!s.owner) e.preventDefault();
};
dlg.onclick = (e) => {
  if (s.owner && (e.target === dlg || dlg.className === "zoom")) dlg.close();
};
async function load() {
  s = await (await fetch("/state")).json();
  if (s.personal) page = s.searchable ? 6 : 5;
  pos = Math.max(
    0,
    s.items.findIndex((p) => !s.labels[p.id]),
  );
  render();
  if (!s.owner) owner();
}
async function send(op, data = {}, after = () => {}) {
  if (busy) return;
  busy = true;
  try {
    const res = await fetch("/action", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-CSRF": s.csrf },
      body: JSON.stringify({ op, rev: s.rev, ...data }),
    });
    if (res.status === 409) {
      dlg.close();
      await load();
      toast("Updated from another tab. Try again.");
      return;
    }
    if (!res.ok) {
      if (dlg.open) {
        let err = dlg.querySelector("output");
        if (err)
          err.textContent =
            "Check the name and selection. Use letters, spaces, periods or hyphens.";
      } else toast("Action unavailable. Check the selection.");
      return;
    }
    s = await res.json();
    if (["label", "identity", "undo"].includes(op)) matches = null;
    dlg.close();
    after();
    render();
  } catch {
    toast("Connection lost. Reopen the local preview.");
  } finally {
    busy = false;
  }
}
function gallery() {
  const options = [
    "All",
    "Unlabeled",
    "Keepers",
    "Everyone",
    "Just us",
    "Never",
  ];
  let rows = s.items.filter(
    (p) =>
      filter === "All" ||
      (filter === "Unlabeled" && !s.labels[p.id]) ||
      (filter === "Keepers" && s.stars[p.id]) ||
      titles[tiers.indexOf(s.labels[p.id])] === filter,
  );
  if (sortBy === "quality")
    rows.sort((a, b) => (b.quality ?? -1) - (a.quality ?? -1));
  if (sortBy === "date")
    rows.sort((a, b) => (Date.parse(b.date) || 0) - (Date.parse(a.date) || 0));
  return `<div class="between wrap shelf"><div class="links">${options.map((n) => btn("filter:" + n, n, filter === n ? "btn selected" : "plain")).join("")}</div><select aria-label="Sort gallery" id="sorting">${[
    ["quality", "Highest quality"],
    ["date", "Most recent"],
    ["original", "Sample order"],
  ]
    .map(
      ([key, n]) =>
        '<option value="' +
        key +
        '" ' +
        (sortBy === key ? "selected" : "") +
        ">" +
        n +
        "</option>",
    )
    .join(
      "",
    )}</select></div><div class="mosaic">${rows.map((p) => btn("open:" + s.items.indexOf(p), img(p) + "<span>" + esc(p.title) + "<small>" + (p.quality === undefined ? "" : icon("star") + " " + p.quality) + "</small></span>", "tile")).join("") || "<p>No matches yet.</p>"}</div>`;
}
document.onchange = (e) => {
  if (e.target.id === "sorting") {
    sortBy = e.target.value;
    render();
  }
};
function render() {
  if (!s.owner) {
    $("#app").innerHTML = '<div class="welcome"></div>';
    return;
  }

  let count = s.items.filter((p) => p.flag && !s.labels[p.id]).length;
  $("#app").innerHTML =
    `<aside>${wordmark}<div class="eyebrow">Workspace</div><nav>${(s.searchable ? [6, 5, 2, 3, 7, 0, 1, 4] : [5, 0, 1, 2, 3, 7, 4]).map((i) => btn("page:" + i, pages[i] + (i === 1 ? `<small>${count}</small>` : ""), i === page ? "active" : "")).join("")}</nav><div class="foot"><nav>${btn("page:4", icon("lock") + "Cloud off · $0", "")}</nav><div class="user"><div class="avatar">${s.owner?.[0] || "–"}</div><div>${s.owner || "Preview"}<br><small>On this Mac</small></div></div></div></aside>
 <main class="${page === 6 ? "discovery" : ""}"><header class="between"><div class="heading"><span class="eyebrow">${s.personal ? "Personal collection" : "Studio collection"} &nbsp; / &nbsp; ${s.items.length} ${s.personal ? "photos" : "frames"}</span><h1>${pages[page]}</h1></div><div class="flex">${btn("help", icon("keys") + " Shortcuts", "plain help")} ${btn("page:4", icon("shield") + (s.personal ? " Private library" : " Demo collection"), "pill")}</div></header>
 ${[review, review, people, albums, report, gallery, findView, framesView][page]()}</main>`;
  $(".current")?.scrollIntoView({ block: "nearest", inline: "nearest" });
}
const undo = () =>
  btn(
    "undo",
    icon("undo") + " Undo <kbd>U</kbd>",
    "plain",
    s.undo ? "" : "disabled",
  );
function review() {
  const arr = list();
  if (!arr.length)
    return `<section class="card empty"><h2>Queue clear</h2><p>All flagged images have room labels.</p>${undo()}${btn("page:0", "Back to labels", "btn primary")}</section>`;
  pos = Math.max(0, Math.min(pos, arr.length - 1));
  let p = arr[pos],
    done = Object.keys(s.labels).length;
  return `<div class="stage"><section><div class="hero ${s.personal ? "real" : ""}">${img(p, true)}${btn("zoom", icon("expand"), "expand", 'aria-label="Enlarge image"')}</div>
 <div class="between meta"><div><h3>${p.title}</h3><small>${p.date} · ${s.personal ? "Private copy" : "Illustration"}</small></div><div class="flex">${square("prev", "prev", "Previous")}<small>${pos + 1} / ${arr.length}</small>${square("next", "next", "Next")}</div></div>
 <div class="strip">${arr
   .slice(Math.max(0, pos - 5), pos + 9)
   .map((v, i) =>
     btn(
       "go:" + arr.indexOf(v),
       img(v) +
         (s.labels[v.id]
           ? '<span class="check">' + icon("check") + "</span>"
           : ""),
       v.id === p.id ? "current" : "",
     ),
   )
   .join("")}</div></section>
 <section class="panel"><div class="between"><h3>Room review</h3><small>${done} of ${s.items.length} labeled</small></div><progress max="${s.items.length}" value="${done}"></progress>
 ${done === s.items.length ? btn("page:3", "Build an album", "btn primary") : ""}${page === 1 ? `<div class="notice">${p.flag}</div>` : ""}<h2>Where does it belong?</h2>
 ${tiers.map((t, i) => btn("label:" + i, `<span class="glyph ${["", "gold", "red"][i]}">${icon(["home", "heart", "eye"][i])}</span><span><b>${titles[i]}</b><small>${["All frames and TV", "Bedroom only", "No screens"][i]}</small></span><kbd>${i + 1}</kbd>`, "choice " + (s.labels[p.id] === t ? "selected" : ""))).join("")}
 <hr><h3>Is this a keeper?</h3><div class="flex grow">${[true, false].map((v, i) => btn("star:" + i, icon(i ? "x" : "star") + (i ? "No" : "Yes") + " <kbd>" + (i ? "X" : "K") + "</kbd>", "btn " + (s.stars[p.id] === v ? "selected" : ""))).join("")}</div><hr>${p.quality == null ? "" : `<div class="vision"><div class="between"><span class="eyebrow">Apple Vision</span><small>On device</small></div><div class="readings"><span><strong>${p.quality}</strong>Quality / 100</span><span><strong>${p.faces}</strong>Faces</span><span><strong>${p.words}</strong>Words</span></div></div>`}<div class="between">${undo()}${btn("skip", "Skip <kbd>Space</kbd>", "plain")}</div></section></div>`;
}
function people() {
  if (s.searchable) return facesView();
  if (s.personal)
    return `<p>Face detection only. No identities or face embeddings are stored.</p><div class="mosaic">${
      s.items
        .filter((p) => p.faces > 0)
        .map((p) =>
          btn(
            "open:" + s.items.indexOf(p),
            img(p) + "<span>" + p.faces + " detected</span>",
            "tile",
          ),
        )
        .join("") || "<p>No faces detected.</p>"
    }</div>`;

  return `<div class="between wrap"><p>Practice grouping with scenes. Face recognition is off.</p>${undo()}</div>${btn("hidden", hidden ? "Hide archived groups" : "Show archived groups", "plain")}<div class="grid">${s.groups.map((g, i) => (g.hidden && !hidden ? "" : `<article class="card"><h2>${esc(g.name || "Group " + (i + 1))}</h2><div class="mini">${g.ids.map((k) => btn("split:" + i + ":" + k, img(item(k)) + (g.ids.length > 1 ? "<span>Split</span>" : ""), "", g.ids.length === 1 ? "disabled" : "")).join("")}</div><div class="links">${btn("rename:" + i, "Name")}${s.groups.length > 1 ? btn("merge:" + i, "Merge") : ""}${btn("hide:" + i, g.hidden ? "Restore" : "Hide")}</div></article>`)).join("")}</div>`;
}
function albums() {
  album = Math.min(album, Math.max(s.albums.length - 1, 0));
  const a = s.albums[album];
  let top = `<div class="between wrap"><div class="links">${s.albums.map((v, i) => btn("album:" + i, esc(v.name), "btn " + (album === i ? "selected" : ""))).join("")}</div><div class="flex">${a?.ids.length ? btn("routeAlbum", "Choose frames") : ""}${undo()}${btn("new", "New album", "btn primary")}</div></div>`;
  if (!a)
    return (
      top +
      `<section class="card empty"><h2>Your first draft</h2><p>Label a scene Everyone or Just us, then create an album for a room.</p>${btn("page:0", "Label photos")}</section>`
    );
  if (a.room === "Private draft")
    return (
      top +
      `<hr><h2>${esc(a.name)}</h2><p class="muted">Private draft · ${a.ids.length} photos · Saved on this Mac only</p><div class="mosaic">${a.ids.map((k) => '<div class="result">' + btn("open:" + s.items.indexOf(item(k)), img(item(k)) + "<span>" + esc(item(k).date) + "</span>", "tile") + btn("drop:" + k, icon("x"), "omit", 'aria-label="Remove from album"') + "</div>").join("")}</div>`
    );
  const available = s.items.filter(
    (p) =>
      !a.ids.includes(p.id) &&
      (s.labels[p.id] === "everyone" ||
        (a.room === "Bedroom" && s.labels[p.id] === "just_us")),
  );
  if (!a.ids.includes(focusId)) focusId = a.ids[0];
  return (
    top +
    `<hr><div class="between wrap"><h2>${a.room} · ${a.ids.length} scenes</h2>${a.approved ? '<span class="pill">Approved locally</span>' : btn("approve", "Approve draft <kbd>A</kbd>", "btn primary", a.ids.length ? "" : "disabled")}</div><p class="muted">Local preview only. Nothing will be uploaded.</p><div class="grid">${a.ids.map((k, i) => `<article class="card ${focusId === k ? "selected" : ""}" tabindex="0" data-focus="${k}" draggable="${!a.approved}">${img(item(k))}<h3>${item(k).title}</h3><p class="muted">${s.labels[k] === "everyone" ? "Everyone" : "Bedroom only"} · ${s.stars[k] ? "Keeper" : "Room match"}</p>${a.approved ? "" : `<div class="links">${i ? square("move:" + k + ":" + (i - 1), "prev", "Earlier") : ""}${i < a.ids.length - 1 ? square("move:" + k + ":" + (i + 1), "next", "Later") : ""}${btn("drop:" + k, "Drop")}${s.labels[k] === "everyone" ? btn("private:" + k, "Just us") : ""}</div>`}</article>`).join("")}</div>${!a.approved && available.length ? '<h2>Available to add</h2><div class="links">' + available.map((p) => btn("keep:" + p.id, "+ " + p.title)).join("") + "</div>" : ""}`
  );
}
function report() {
  return `<div class="between wrap"><p>Preview activity · ${s.rev} recorded actions</p><span class="pill">${icon("lock")} Spending locked</span></div><div class="grid">${[
    ["AI spend", "$0.00", "0 cloud requests"],
    ["Hard limit", "$0.00", "Paid requests blocked"],
    ["Judging", "Off", "Room decisions are manual"],
  ]
    .map(
      (r) =>
        `<section class="card"><h3>${r[0]}</h3><p class="big">${r[1]}</p><small>${r[2]}</small></section>`,
    )
    .join("")}</div><section class="card"><h2>Room decisions</h2>${[
    ...tiers,
    undefined,
  ]
    .map((t, i) => {
      let v = s.items.filter((p) => s.labels[p.id] === t).length;
      return `<div class="between"><b>${titles[i] || "Unlabeled"}</b>${v}</div><progress max="${s.items.length}" value="${v}"></progress>`;
    })
    .join(
      "",
    )}<small>${s.items.length} ${s.personal ? "private photos" : "synthetic scenes"} · ${Object.values(s.stars).filter(Boolean).length} keepers · ${s.albums.length} albums</small></section><hr><h2>Model comparison</h2><p>Apple Vision analyzed ${s.items.filter((p) => p.quality != null).length} images locally. Quality is an aesthetic estimate. Guest safety has not been evaluated. Search uses local SigLIP embeddings and face groups. Optional Qwen reranking stays on this Mac.</p>`;
}
function run(action) {
  const [op, k, v] = action.split(":"),
    i = Number(k),
    p = list()[pos],
    id = p?.id;
  if (op === "owner") return send(op, { value: k });
  if (!s.owner) return;
  if (frameAction(op, k) || searchAction(op, k)) return;
  if (op === "filter") {
    filter = k;
    render();
    return;
  }
  if (op === "open") {
    page = 0;
    pos = i;
    render();
    scrollTo(0, 0);
    return;
  }
  if (op === "page") {
    page = i;
    pos = 0;
    render();
    scrollTo(0, 0);
    return;
  }
  if (op === "help")
    return modal(
      "<h2>Keyboard shortcuts</h2><p>1 Everyone · 2 Just us · 3 Never</p><p>K Keeper · X Not a keeper<br>Space Skip · U Undo<br>Left / right Browse · Esc Close</p><p>In albums, K keeps the selected scene, X drops it, 2 makes it private and A approves the draft.</p>" +
        btn("close", "Done"),
    );
  if (op === "close") return dlg.close();
  if (op === "undo" && s.undo)
    return send("undo", {}, () => {
      if (page < 2) pos = Math.max(0, pos - 1);
      toast("Last action undone");
    });
  if (op === "zoom") return modal(img(p, true), true);
  if (op === "go" || op === "next" || op === "prev") {
    pos =
      op === "go"
        ? i
        : (pos + (op === "next" ? 1 : -1) + list().length) % list().length;
    return render();
  }
  if (op === "star") return send(op, { id, value: i === 0 });
  if (op === "label" || op === "skip")
    return send(op, { id, value: tiers[i] }, () => {
      if (page === 1 && op === "label") return;
      const arr = list();
      let next = arr.findIndex((x, j) => j > pos && !s.labels[x.id]);
      if (next < 0) next = arr.findIndex((x) => !s.labels[x.id]);
      pos = op === "skip" || next < 0 ? (pos + 1) % arr.length : next;
      if (op === "label") toast(titles[i] + " · Saved");
    });
  if (op === "hidden") {
    hidden = !hidden;
    return render();
  }
  if (op === "hide" || op === "split") return send(op, { index: i, id: v });
  if (op === "album") {
    album = i;
    return render();
  }
  if (op === "new" || op === "rename" || op === "merge") {
    let create = op === "new",
      merge = op === "merge";
    modal(
      `<form data-op="${op}" data-index="${i}"><h2>${create ? "New album" : merge ? "Merge with" : "Name group"}</h2>${merge ? '<select aria-label="Group">' + s.groups.map((g, j) => (i === j ? "" : `<option value="${j}">${esc(g.name || "Group " + (j + 1))}</option>`)).join("") + "</select>" : `<input aria-label="Name" required maxlength="60" placeholder="Name" value="${create ? "" : esc(s.groups[i].name)}">`}${create ? "<label>Room<select><option>Living room</option><option>Bedroom</option><option>TV</option></select></label><p>Includes eligible scenes unless marked as non-keepers. No cloud calls.</p>" : ""}<output></output><div class="flex"><button class="btn primary">Save</button><button type="button" class="btn" data-act="close">Cancel</button></div></form>`,
    );
    return;
  }
  if (op === "private") return send("label", { id: k, value: "just_us" });
  if (["approve", "drop", "move", "keep"].includes(op))
    return send(op, { index: album, id: k, target: Number(v) }, () => {
      if (op === "approve") toast("Approved on this Mac");
    });
}
document.onsubmit = (e) => {
  e.preventDefault();
  if (searchSubmit(e)) return;
  const { op, index } = e.target.dataset;
  send(
    op === "new" ? "create" : op,
    {
      index: +index,
      name: $("dialog input")?.value,
      room: $("dialog select")?.value,
      target: Number($("dialog select")?.value),
    },
    () => {
      if (op === "new") album = s.albums.length - 1;
    },
  );
};
document.onclick = (e) => {
  const act = e.target.closest("[data-act]")?.dataset.act;
  if (act) return run(act);
  const card = e.target.closest("[data-focus]");
  if (card) {
    focusId = card.dataset.focus;
    render();
  }
};
document.ondragstart = (e) => {
  drag = e.target.closest("[data-focus]")?.dataset.focus;
};
document.ondragover = (e) => {
  if (drag) e.preventDefault();
};
document.ondrop = (e) => {
  e.preventDefault();
  let k = e.target.closest("[data-focus]")?.dataset.focus;
  if (k && drag) run("move:" + drag + ":" + s.albums[album].ids.indexOf(k));
  drag = null;
};
document.onkeydown = (e) => {
  if (
    dlg.open &&
    dlg.className === "zoom" &&
    page === 6 &&
    matches &&
    ["ArrowLeft", "ArrowRight"].includes(e.key)
  ) {
    activeShot =
      (activeShot + (e.key === "ArrowLeft" ? -1 : 1) + matches.ids.length) %
      matches.ids.length;
    dlg.innerHTML = img(item(matches.ids[activeShot]), true);
    return;
  }
  if (e.target.matches("input,select,textarea")) return;
  if (dlg.open || busy || e.metaKey || e.ctrlKey || e.altKey || e.repeat)
    return;
  const k = e.key.toLowerCase();
  if (k === "u") {
    run("undo");
    return;
  }
  if (page < 2 && list().length) {
    let act = {
      1: "label:0",
      2: "label:1",
      3: "label:2",
      k: "star:0",
      x: "star:1",
      " ": "skip",
      arrowleft: "prev",
      arrowright: "next",
    }[k];
    if (act) {
      e.preventDefault();
      run(act);
    }
  }
  if (
    page === 3 &&
    s.albums[album] &&
    s.albums[album].room !== "Private draft" &&
    !s.albums[album].approved
  ) {
    const id = e.target.closest("[data-focus]")?.dataset.focus || focusId;
    if (k === "a") run("approve");
    else if (id && k === "k") {
      let ids = s.albums[album].ids;
      focusId = ids[(ids.indexOf(id) + 1) % ids.length];
      render();
    } else if (id && ["x", "2"].includes(k))
      run((k === "x" ? "drop:" : "private:") + id);
  }
};
load().catch(() => toast("Session expired. Reopen Jharokha."));
