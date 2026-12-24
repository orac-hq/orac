// What the fields for words have in common: the one of the chat (./chat.js), the one for a text on the television (./type.js),
// and the text of a file (./file_text.js).

const field = () => document.querySelector(".say textarea, .type textarea, .file-text textarea")

const onPhone = () => matchMedia("(width < 600px)").matches

// Whether a keyboard on the glass covers the lower part of the page now, on a phone or on a tablet.
export const keyboardIsUp = () => document.documentElement.classList.contains("keyboard-up")

// Tab, Start and Select write nothing, so they stay the ways out.
const WAYS_OUT = ["Tab", "Pause", "PrintScreen"]

const WORDS = ["Enter", "Backspace", "Delete", "ArrowLeft", "ArrowRight"]

// Whether a key of the keyboard belongs to the words. Then it is no button of a remote.
//
// The chat takes every letter, also when a person touched something else last. But while Claude asks, A and B are the
// answer, until a person touches the field. The remote has a use for the letters too. So there they are words only while a
// person writes, and then every other key is quiet as well.
export const writes = ({key, code}) => {
  const words = field()
  if (!words) return false

  const inHand = words === document.activeElement
  if (words.closest(".type")) return inHand && !WAYS_OUT.includes(code)

  const listens = inHand || !document.getElementById("ask")
  return listens && (key.length === 1 || WORDS.includes(key))
}

// On a phone the keyboard would cover half of the page, so there a person asks for it with a finger.
export const openKeyboard = () => onPhone() || field()?.focus()

// On an iPhone, the grey bar above the keyboard stayed on the screen when the keyboard was gone. The likely cause is a
// focus that ends late, or with its field. So it ends at the push itself.
export const closeKeyboard = () => (onPhone() || keyboardIsUp()) && field()?.blur()

// The keyboard of a phone comes over the page. It must not take the page along, and it must not stay behind.
export const underKeyboard = signal => {
  // A browser takes the same function only once for an event. The field of the next page is there before the one of this page
  // goes, and it would then have none. So each field gets functions of its own.
  const on = (place, event, act) => place?.addEventListener(event, () => act(), {signal})
  // A push on a button would take the keyboard away before the click. The page then gets higher, and the button moves
  // away under the finger.
  window.addEventListener("mousedown", event => event.target.closest("button") && event.preventDefault(), {signal})
  // Before another page comes. The browser's own way back says only the second of these.
  for (const leaves of ["phx:page-loading-start", "popstate"]) on(window, leaves, closeKeyboard)
  for (const moves of ["resize", "scroll"]) on(window.visualViewport, moves, fitScreen)
  signal.addEventListener("abort", () => cover(0))
}

// The keyboard of an iPhone lies over the page, and does not make it smaller. So the page leaves out what the keyboard
// covers. The phone also scrolls to the field by itself, which is not needed then.
const fitScreen = () => {
  const {height, scale} = window.visualViewport
  if (scale !== 1) return

  cover(Math.round(window.innerHeight - height))
  window.scrollTo(0, 0)
}

// A tablet with a keyboard of its own shows only a low bar on the glass.
const cover = height => {
  const {style, classList} = document.documentElement
  style.setProperty("--covered", `${height}px`)
  classList.toggle("keyboard-up", height > window.innerHeight / 5)
}
