const roomNames = {
  living: "Living Room",
  bedroom: "Bedroom",
  both: "Both",
  none: "None",
};
let routeIds = [],
  routeIndex = 0,
  lastRoute = null;
function openRoutes(ids, index, undoIndex = null) {
  routeIds = [...ids];
  routeIndex = index;
  lastRoute = undoIndex;
  const id = ids[index],
    tier = s.labels[id],
    current = s.destinations?.[id];
  dlg.className = "routes";
  dlg.innerHTML = `<div class="between">${btn("routeBack", "‹ Back", "plain", index ? "" : "disabled")}<strong>${index + 1} of ${ids.length}</strong>${btn("close", "Done", "plain")}</div>
 ${img(item(id), true)}
 <div class="between"><strong>${roomNames[current] || "Choose a frame"}</strong>${undoIndex !== null ? btn("routeUndo", "Undo", "plain") : ""}</div>
 <p>${tier === "just_us" ? "Just us · Bedroom only" : tier === "everyone" ? "Everyone · Approved for guests" : "Choose where to show this photo."} · Saved on this Mac</p>
 <div class="choices">${Object.entries(roomNames)
   .map(([value, label]) =>
     btn(
       "assign:" + value,
       label,
       "btn" + (value === current ? " primary" : ""),
       tier === "just_us" && ["both", "living"].includes(value)
         ? "disabled"
         : "",
     ),
   )
   .join("")}${btn("assign:pass", "Pass", "plain")}</div><output></output>`;
  if (!dlg.open) dlg.showModal();
}
function roomIds(room) {
  return s.items
    .map((p) => p.id)
    .filter(
      (id) =>
        [room, "both"].includes(s.destinations?.[id]) &&
        (s.labels[id] === "everyone" ||
          (room === "bedroom" && s.labels[id] === "just_us")),
    );
}
function framesView() {
  return (
    `<p>Saved on this Mac. Nothing has been uploaded or synced to your phone.</p>${undo()}` +
    ["living", "bedroom"]
      .map((room) => {
        const ids = roomIds(room);
        return `<hr><div class="between"><h2>${roomNames[room]} · ${ids.length}</h2>${ids.length ? btn("room:" + room, "Review") : ""}</div><p class="muted">${room === "living" ? "Approved for guests" : "May include private photos"}</p><div class="mosaic">${ids.map((id, i) => btn("room:" + room + "-" + i, img(item(id)), "tile")).join("")}</div>`;
      })
      .join("") +
    "<p>None clears a local choice. Pass leaves it unchanged. Neither removes photos already on a frame.</p>"
  );
}
function frameAction(op, k) {
  if (!["routeAlbum", "room", "assign", "routeBack", "routeUndo"].includes(op))
    return false;
  if (busy) return true;
  if (op === "routeAlbum") openRoutes(s.albums[album].ids, 0);
  else if (op === "room") {
    const [room, index] = k.split("-");
    openRoutes(roomIds(room), Number(index || 0));
  } else if (op === "routeBack")
    openRoutes(routeIds, routeIndex - 1, lastRoute);
  else if (op === "routeUndo") {
    const draft = matches;
    send("undo", {}, () => {
      matches = draft;
      openRoutes(routeIds, lastRoute);
    });
  } else {
    const id = routeIds[routeIndex];
    const advance = () => {
      if (routeIndex + 1 < routeIds.length)
        openRoutes(
          routeIds,
          routeIndex + 1,
          k === "pass" ? lastRoute : routeIndex,
        );
      else {
        dlg.close();
        toast("Review complete · See Frames for your choices");
      }
    };
    if (k === "pass") advance();
    else {
      const guest = ["living", "both"].includes(k) && !s.labels[id];
      if (
        guest &&
        !confirm(
          "Mark this photo Everyone and allow guests to see it in the Living Room?",
        )
      )
        return true;
      send("destination", { id, value: k, guest }, advance);
    }
  }
  return true;
}
document.addEventListener("keydown", (e) => {
  if (!dlg.open || dlg.className !== "routes" || busy || e.repeat) return;
  if (e.key === "ArrowLeft" && routeIndex) frameAction("routeBack");
  if (e.key === "ArrowRight") frameAction("assign", "pass");
});
