import {closeKeyboard, fieldEars, underKeyboard} from "./writing"

// How long a text stays that nobody touches. It can be a password, and a handheld lies where everybody in the house sees it.
const KEEP_MS = 60_000

// The words for a text on the television (OracWeb.Type). They stay in the field until the device has them.
export default {
  mounted() {
    this.ears = fieldEars()
    const {signal} = this.ears
    this.words = this.el.querySelector("textarea")
    this.el.addEventListener("submit", event => this.send(event), {signal})
    this.words.addEventListener("keydown", event => this.key(event), {signal})
    this.words.addEventListener("blur", () => this.updated(), {signal})
    this.words.addEventListener("input", () => this.keep(), {signal})
    underKeyboard(signal)
    this.handleEvent("type", () => this.words.focus())
    this.handleEvent("typed", () => this.taken())
  },

  // The field never goes away from a person who types. Else the next letters would be keys of the remote.
  updated() {
    const typing = this.words === document.activeElement
    this.words.disabled = ["closed", "away"].includes(this.el.dataset.field) && !typing
  },

  destroyed() {
    this.ears.abort()
    clearTimeout(this.kept)
  },

  keep() {
    clearTimeout(this.kept)
    this.kept = setTimeout(() => { this.words.value = "" }, KEEP_MS)
  },

  key(event) {
    const {key, code, repeat, isComposing} = event
    if (code === "Pause" || (key === "Escape" && !isComposing)) {
      // Else the same push would also be a key of the remote.
      event.preventDefault()
      event.stopPropagation()
      this.words.blur()
    } else if (key === "Enter" && !isComposing) {
      event.preventDefault()
      // On a phone the field gives up the focus here. Else the same push would then be OK in the room.
      event.stopPropagation()
      if (!repeat) this.el.requestSubmit()
    }
  },

  send(event) {
    event.preventDefault()
    const text = this.words.value
    if (text.trim() === "" || this.el.querySelector("[type=submit]").disabled) return

    this.sent = text
    this.keep()
    this.pushEvent("type", {text}).catch(() => {})
    closeKeyboard()
  },

  // A person can have typed something else by now.
  taken() {
    if (this.words.value === this.sent) {
      this.words.value = ""
      this.words.blur()
    }
    this.sent = undefined
  },
}
