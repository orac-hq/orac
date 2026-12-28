import {pushesHere} from "./tab"

// What the fields for words have in common: the one of the chat (./chat.js), the one for a text on the television (./type.js),
// the name and the text of a file (./file_text.js), the name of a new room (./new_room.js), and that of a phone (./field.js).

const FIELDS = ".say textarea, .type textarea, .its-name, .file-text textarea"

const field = () => document.querySelector(FIELDS)

// Safari before 16.4 does not know `(width < 600px)`.
export const onPhone = () => matchMedia("(max-width: 599.98px)").matches

// Inside Home Assistant the page is in a frame. A keyboard on the glass then lies over the window around it, and only that
// window hears of it.
const around = window.frameElement ? window.parent : window

// Whether a keyboard on the glass covers the lower part of the page now, on a phone or on a tablet.
export const keyboardIsUp = () => document.documentElement.classList.contains("keyboard-up")

// Tab, Start and Select write nothing, so they stay the ways out.
const WAYS_OUT = ["Tab", "Pause", "PrintScreen"]

const WORDS = ["Enter", "Backspace", "Delete", "ArrowLeft", "ArrowRight"]

// Whether a key of the keyboard belongs to the words. Then it is no button of a remote.
//
// The chat takes every letter, also when a person touched something else last. But while Claude asks, A and B are the
// answer, until a person touches the field. The remote has a use for the letters too. So there they are words only while a
// person writes, and then every other key is quiet as well. While the list of the rooms is open, each key is for that.
export const writes = event => {
  const words = field(), {key, code} = event
  if (!words || pushesHere(event) || document.querySelector(".room-list")) return false

  const inHand = words === document.activeElement
  if (words.closest(".type")) return inHand && !WAYS_OUT.includes(code)

  // Behind this field are the answers of a card. No button works them now.
  const newRoom = words.closest(".new-room")
  if (newRoom) return "open" in newRoom.dataset && !WAYS_OUT.includes(code)

  // It ends the writing. A second push then leaves the chat, and with it what nobody has sent.
  if (key === "Escape") return inHand && words.value !== ""

  const listens = inHand || !document.querySelector(".ask")
  return listens && (key.length === 1 || WORDS.includes(key))
}

// On a phone the keyboard would cover half of the page, so there a person asks for it with a finger.
export const openKeyboard = () => onPhone() || field()?.focus()

// On an iPhone, the grey bar above the keyboard stayed on the screen when the keyboard was gone. The likely cause is a
// focus that ends late, or with its field. So it ends at the push itself.
export const closeKeyboard = () => (onPhone() || keyboardIsUp()) && document.activeElement?.closest(FIELDS)?.blur()

// The ears of a field. They go with it, and with the page: when a frame is gone, Safari still calls its ears on the window
// around it.
export const fieldEars = () => {
  const ears = new AbortController()
  window.addEventListener("pagehide", () => ears.abort(), {signal: ears.signal})
  return ears
}

// The keyboard of a phone comes over the page. It must not take the page along, and it must not stay behind.
export const underKeyboard = signal => {
  // A browser takes the same function only once for an event. The field of the next page is there before the one of this page
  // goes, and it would then have none. So each field gets functions of its own.
  const on = (place, event, act) => place?.addEventListener(event, () => act(), {signal})
  // A push on a button would take the keyboard away before the click. The page then gets higher, and the button moves
  // away under the finger.
  window.addEventListener("mousedown", event => event.target.closest("button") && event.preventDefault(), {signal})
  // Before another page comes. The browser's own way back says only the second of these. A gap in the connection says the
  // first one too, but then the same page comes back, and a person goes on with their words.
  window.addEventListener("phx:page-loading-start", ({detail}) => detail.kind !== "error" && closeKeyboard(), {signal})
  on(window, "popstate", closeKeyboard)
  for (const moves of ["resize", "scroll"]) on(around.visualViewport, moves, fitScreen)
  // Safari says only at the end that the keyboard has gone. So the page goes down with the focus, and the keyboard uncovers it.
  // It waits for one frame: a push that ends the focus must find its place where the finger was.
  on(window, "focusout", () => requestAnimationFrame(fitScreen))
  if (SCROLLS_TO_FIELDS) window.addEventListener("focusin", standStill, {signal})
  signal.addEventListener("abort", () => cover(0))
}

// Only the engine of an iPhone and an iPad knows this rule.
const SCROLLS_TO_FIELDS = CSS.supports("-webkit-touch-callout", "none")

// It scrolls to a field that gets the focus, by the place that the field had without the keyboard. The page has made room
// for the keyboard by then. So the whole page went up out of sight, and came back. But it does not scroll to a field that
// nobody can see. So the field is gone for one frame.
const standStill = ({target: words}) => {
  if (!words.matches(FIELDS)) return

  words.style.opacity = 0
  requestAnimationFrame(() => requestAnimationFrame(() => { words.style.opacity = "" }))
}

// The keyboard of an iPhone lies over the page, and does not make it smaller. So the page leaves out what the keyboard
// covers. Where the phone has scrolled by itself, the page goes back.
const fitScreen = () => {
  const {height, scale} = around.visualViewport
  if (scale !== 1) return

  const writing = document.activeElement?.matches("input, textarea")
  cover(writing ? Math.max(0, Math.round(lowerEdge() - height)) : 0)
  around.scrollTo(0, 0)
}

// How far down the page goes in the window that the person sees.
const lowerEdge = () => {
  const {frameElement: frame, innerHeight} = window
  if (!frame) return innerHeight

  return innerHeight + around.scrollY + frame.getBoundingClientRect().top + parseFloat(getComputedStyle(frame).paddingTop)
}

// A tablet with a keyboard of its own shows only a low bar on the glass.
const cover = height => {
  const {style, classList} = document.documentElement
  style.setProperty("--covered", `${height}px`)
  classList.toggle("keyboard-up", height > window.innerHeight / 5)
}
