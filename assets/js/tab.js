// On a computer, Tab leads a person from part to part, as on any other page in a browser. The browser does that, and the page
// shows the place (`by-tab` in assets/css/app.css). Enter or Space then pushes the part there.
//
// On a handheld with buttons, Tab is one of them (lib/orac_web/buttons.ex), except on a page that takes no buttons.

import {hasButtons} from "./handheld"

const {documentElement: html} = document

// The last part that got the focus. It can be gone by now.
let place

// Whether the last key was a Tab that leads. In Safari it leads only to fields, until a person changes that in the settings or
// holds Option down.
let leads = false

// What the next push of a key is for: the part with the ring after `keys`, the part with the focus after `tab`. The page shows
// a sign for these two alone. A finger needs none.
export const pointsBy = way => {
  leads = false
  for (const one of ["keys", "tab"]) html.classList.toggle(`by-${one}`, one === way)
}

const isButton = () => hasButtons() && document.getElementById("hands")?.dataset.codes.split(" ").includes("Tab")

export const leadsOn = ({code, ctrlKey, metaKey}) => code === "Tab" && !ctrlKey && !metaKey && !isButton()

export const byTab = () => html.classList.contains("by-tab") && !isButton()

// Whether this key is for the part where Tab has led a person. Then it is no button, and it belongs to no words. That is also
// so when the part is gone, or dim: a person who pushes `Brighter` once too often does not mean `Turn off`.
export const pushesHere = ({code}) => byTab() && ["Enter", "Space"].includes(code) && !place.matches("input, textarea")

// A card with a question comes first on its page, and so does the list of the rooms. So Tab goes round among the answers or the
// rooms, as in any dialog. The page itself gives the focus to one of them, and a person sees no place before the first Tab. So
// that one begins at the first of them.
const goRound = (event, card) => {
  const parts = [...card.querySelectorAll("button:enabled, input")].filter(isShown)
  const at = byTab() ? parts.indexOf(document.activeElement) : -1
  event.preventDefault()
  parts.at(event.shiftKey ? Math.max(at, 0) - 1 : (at + 1) % parts.length).focus()
  pointsBy("tab")
}

const isShown = part => part.getClientRects().length > 0

window.addEventListener("keydown", event => {
  leads = leadsOn(event)
  // In the chat, the list lies over a question of Claude.
  const card = document.querySelector(".room-list") ?? document.querySelector(".ask")
  if (leads && card && !event.isComposing) goRound(event, card)
}, {capture: true})
window.addEventListener("focusin", ({target}) => {
  place = target
  if (leads) pointsBy("tab")
})
