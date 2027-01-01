let queryText = "",
  matches = null,
  searching = false,
  warning = "",
  deep = false,
  activeShot = 0,
  priorQuery = "",
  showSingles = false;
const samples = [
  "20 photos where I look calm",
  "12 candid photos of us",
  "20 photos from April 2024",
  "10 outdoor portraits",
];
const glass =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7"><circle cx="10" cy="10" r="7"/><path d="M15 15l6 6"/></svg>';
const portrait = (i) =>
  `<img class="portrait" loading="lazy" alt="Group example" src="/face/${i}">`;
function findView() {
  const named = s.people.filter((x) => x.name),
    suggested = s.people.slice(0, 6);
  const q = queryText;
  const recent = s.items
    .filter((p) => !p.utility && s.labels[p.id] !== "never")
    .sort((a, b) => b.quality - a.quality)
    .slice(0, 10);
  const hero = `<section class="finder"><div class="eyebrow">Your photo library &nbsp; / &nbsp; ${s.items.length} photos</div>
 <h1>What would you like to <em>remember?</em></h1>
 <form id="ask"><div class="searchwell">${glass}<input type="text" maxlength="320" id="prompt" required aria-label="Photo request" autocomplete="off" placeholder="20 photos of me and my wife from spring 2024" value="${esc(q)}"><button class="btn primary" ${searching ? "disabled" : ""}>${searching ? "Searching…" : "Create draft"}</button></div>
 <div class="between wrap refinements"><div class="flex wrap">${samples.map((x, i) => btn("sample:" + i, esc(x), "chip")).join("")}</div><label class="flex"><input type="checkbox" id="deep" ${deep ? "checked" : ""}>Closer look with Qwen</label></div></form></section>`;
  const pending = searching
    ? `<div class="notice" role="status">${deep ? "Comparing the strongest matches on this Mac. This can take a minute." : "Searching on this Mac…"}</div>`
    : "";
  const error = warning
    ? `<div class="notice between">${esc(warning)} ${/People|person|name/.test(warning) ? btn("page:2", "Open People") : ""}</div>`
    : "";
  const intro = `<div class="between wrap sectionhead"><div><h2>${named.length ? "Your people" : "Put names to faces"}</h2><small>${named.length ? "Search by name or relationship." : "Choose yourself first, then name the people you search for."}</small></div>${btn("page:2", "All people", "plain")}</div>
 <div class="faceband">${suggested.map((x) => btn("person:" + x.key, portrait(x.examples[0]) + "<span>" + esc(x.name || "Add name") + "</span><small>" + x.count + " photos</small>", "facepick")).join("")}</div>
 <div class="between sectionhead"><h2>From your library</h2>${btn("page:5", "View gallery", "plain")}</div><div class="mosaic">${recent.map((p) => btn("open:" + s.items.indexOf(p), img(p) + "<span>" + esc(p.date) + "</span>", "tile")).join("")}</div>`;
  if (!matches) return hero + pending + error + intro;
  const m = matches;
  const tags = [
    m.period,
    ...m.people,
    m.visual,
    m.reranked ? m.reranked + " reviewed by Qwen" : "",
  ].filter(Boolean);
  return (
    hero +
    pending +
    error +
    `<div class="between wrap sectionhead"><div><h2>${m.ids.length} of ${m.target} photos</h2><p class="muted">${tags.map(esc).join(" &nbsp; · &nbsp; ") || "Ranked by quality"}</p></div><div class="flex">${btn("fresh", "Start over", "plain")}${m.ids.length ? btn("shot:0", "Choose frames") + btn("saveDraft", "Save album", "btn primary") : ""}</div></div>
 ${m.eligible < m.target ? `<div class="notice">Only ${m.eligible} photos match the date and people filters. Try a wider date range or fewer people.</div>` : ""}
 ${m.visual ? '<p class="muted">Ranked by visual similarity. Expressions are estimates. Review the draft before saving.</p>' : ""}
 ${m.ids.length ? `<form id="refine" class="flex"><input id="extra" aria-label="Refine results" placeholder="Refine this draft, e.g. outdoors, smiling, or only 10" maxlength="120" required><button class="btn">Refine</button></form>` : ""}
 <div class="mosaic">${m.ids.map((id, i) => `<div class="result">${btn("shot:" + i, img(item(id)) + "<span>" + esc(item(id).date) + "<small>#" + (i + 1) + "</small></span>", "tile")}${btn("omit:" + i, icon("x"), "omit", 'aria-label="Remove from draft"')}</div>`).join("")}</div>`
  );
}
function facesView() {
  let groups = s.people.filter((p) => showSingles || p.count > 1 || p.name);
  return `<div class="between wrap"><p>Names are shared. Relationships are relative to ${esc(s.owner)}. Check each group before naming it.</p>${undo()}</div><div class="between wrap"><p class="muted">Use the same name to link separate groups for one person.</p>${btn("singles", showSingles ? "Hide single appearances" : "Show single appearances", "plain")}</div>
 <div class="facesgrid">${groups.map((x) => btn("person:" + x.key, portrait(x.examples[0]) + "<b>" + esc(x.name || "Add name") + "</b><small>" + esc(x.relation ? x.relation + " · " : "") + x.count + " photos</small>", "facepick")).join("")}</div>`;
}
function personDialog(k) {
  const x = s.people.find((v) => v.key === k);
  modal(`<form id="identity" data-key="${k}"><h2>Who is this?</h2><p>${x.count} possible matches. Check the examples below.</p><div class="examples">${x.examples.map(portrait).join("")}</div>
 <details class="corrections"><summary>Check all faces · ${x.excluded.length} excluded</summary><p>Uncheck mismatches to leave them out of this person’s searches.</p><div class="inspect">${x.members.map((j) => "<label>" + portrait(j) + '<input type="checkbox" aria-label="Include this face" value="' + j + '" ' + (x.excluded.includes(j) ? "" : "checked") + "></label>").join("")}</div></details>
 <label>Name<input id="personname" maxlength="48" required autocomplete="off" placeholder="Name" value="${esc(x.name)}" list="known"></label>
 <datalist id="known">${s.people
   .filter((y) => y.name)
   .map((y) => '<option value="' + esc(y.name) + '"></option>')
   .join("")}</datalist>
 <label>Relationship to ${esc(s.owner)}<input id="relation" maxlength="25" list="relations" placeholder="Wife, mother, friend…" value="${esc(x.relation)}"></label>
 <datalist id="relations">${["Me", "Wife", "Husband", "Partner", "Mother", "Father", "Sister", "Brother", "Daughter", "Son", "Friend"].map((v) => '<option value="' + v + '"></option>').join("")}</datalist>
 <div class="links">${btn("self", "This is me", "chip", 'type="button"')}${x.name ? btn("forget:" + k, "Clear name", "chip", 'type="button"') : ""}</div>
 <output></output><div class="flex"><button class="btn primary">Save person</button><button type="button" class="btn" data-act="close">Cancel</button></div></form>`);
}
async function searchFor(text) {
  if (searching || !text.trim()) return;
  queryText = text.trim();
  searching = true;
  warning = "";
  matches = null;
  page = 6;
  render();
  try {
    const response = await fetch("/search", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-CSRF": s.csrf },
      body: JSON.stringify({ prompt: queryText, deep }),
    });
    const data = await response.json();
    if (response.ok) {
      matches = data;
      priorQuery = queryText;
    } else warning = data.detail || "Try a different request.";
  } catch {
    warning = "The local search did not finish. Try a shorter request.";
  } finally {
    searching = false;
    render();
  }
}
function searchAction(op, k) {
  if (op === "sample") {
    searchFor(samples[+k]);
    return true;
  }
  if (op === "person") {
    personDialog(k);
    return true;
  }
  if (op === "self") {
    $("#personname").value = s.owner;
    $("#relation").value = "me";
    return true;
  }
  if (op === "forget") {
    send("identity", { key: k, name: "", relation: "" }, () => {
      matches = null;
      warning = "";
    });
    return true;
  }
  if (op === "singles") {
    showSingles = !showSingles;
    render();
    return true;
  }
  if (op === "fresh") {
    matches = null;
    queryText = "";
    warning = "";
    render();
    return true;
  }
  if (op === "omit") {
    matches.ids.splice(+k, 1);
    render();
    return true;
  }
  if (op === "shot") {
    openRoutes(matches.ids, +k);
    return true;
  }
  if (op === "saveDraft") {
    modal(
      `<form id="saveDraft"><h2>Save private album</h2><p>${matches.ids.length} photos · On this Mac only. Room labels will stay unchanged.</p><label>Album name<input required maxlength="60" value="${esc(priorQuery.slice(0, 60))}"></label><output></output><div class="flex"><button class="btn primary">Save album</button><button class="btn" data-act="close" type="button">Cancel</button></div></form>`,
    );
    return true;
  }
  return false;
}
function searchSubmit(e) {
  if (e.target.id === "ask") {
    deep = $("#deep").checked;
    searchFor($("#prompt").value);
    return true;
  }
  if (e.target.id === "identity") {
    const name = $("#personname").value.trim(),
      relation = $("#relation").value.trim().toLowerCase();
    if (relation === "me" && name.toLowerCase() !== s.owner.toLowerCase()) {
      $("dialog output").textContent = "Use This is me for your own profile.";
      return true;
    }
    send(
      "identity",
      {
        key: e.target.dataset.key,
        name,
        relation,
        excluded: Array.from(
          e.target.querySelectorAll(".inspect input:not(:checked)"),
          (i) => +i.value,
        ),
      },
      () => {
        matches = null;
        warning = "";
        toast("Saved on this Mac");
      },
    );
    return true;
  }
  if (e.target.id === "saveDraft") {
    send(
      "save_search",
      { ids: matches.ids, name: $("dialog input").value },
      () => {
        album = s.albums.length - 1;
        page = 3;
        toast("Private album saved");
      },
    );
    return true;
  }
  if (e.target.id === "refine") {
    let add = $("#extra").value.trim(),
      base = priorQuery;
    const size = add.match(/\b(\d{1,3})\b/);
    if (size) {
      base = base.replace(/\b\d{1,3}\b/, "");
      add = add.replace(size[0], "");
      base = size[0] + " " + base;
    }
    if (/\b(19|20)\d\d\b/.test(add))
      base = base.replace(
        /\b((?:19|20)\d\d|spring|summer|winter|autumn|fall|january|february|march|april|may|june|july|august|september|october|november|december)\b/gi,
        "",
      );
    searchFor(base + " " + add);
    return true;
  }
  return false;
}
document.addEventListener("input", (e) => {
  if (e.target.id === "prompt") queryText = e.target.value;
  if (e.target.id === "deep") deep = e.target.checked;
});
