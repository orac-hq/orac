// Inside Home Assistant, the page stands in a frame (ha-panel-app in its frontend). Home Assistant keeps the edges of the
// screen free around that page, eg for the home bar of an iPhone, and paints them in its own colour. A page that asks for the
// edges gets them, and hears how wide they are. So this one goes down to the edge of the glass, and keeps the room for the
// home bar free itself (`--inset-*` in assets/css/app.css).
//
// A Home Assistant that does not know this gives no answer, and keeps the edges.

const {style, classList} = document.documentElement

const frame = window.frameElement

// On a phone, a line of Home Assistant stands above the page, and the clock is in that line.
const above = () => frame.getBoundingClientRect().top

// These come as words, eg "34px".
const size = words => parseFloat(words) || 0

// Whether the edges belong to this page.
let ours

const ask = () =>
  window.parent.postMessage({type: "home-assistant/subscribe-properties", handleSafeArea: ours}, location.origin)

const hear = edges => {
  // With no such line, eg on a tablet, the clock would stand on this page. Its colour goes with the page of Home Assistant, and
  // on a dark one a person could not read it.
  const free = size(edges.top) <= above()
  if (free !== ours) {
    ours = free
    return ask()
  }

  for (const edge of ["right", "bottom", "left"]) style.setProperty(`--inset-${edge}`, `${ours ? size(edges[edge]) : 0}px`)
}

if (frame && classList.contains("in-home-assistant")) {
  // It says this again when the window gets another size.
  window.addEventListener("message", ({source, data}) => {
    if (source === window.parent && data?.type === "home-assistant/properties" && data.safeAreaInsets) hear(data.safeAreaInsets)
  })
  ours = above() > 0
  ask()
}
