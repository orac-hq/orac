import {closeKeyboard, openKeyboard, underKeyboard, writes} from "./writing"

// The words that a person types or dictates to Claude (OracWeb.Chat), and the lines of the chat.

// The chat of this tab. The app keeps the chat, so it is still there after a phone slept. Nobody can guess
// the id, so nobody reads the chat of another screen.
export const ownChat = () => {
  const id = sessionStorage.getItem("chat") ?? [...crypto.getRandomValues(new Uint8Array(16))].map(byte => byte.toString(16).padStart(2, "0")).join("")
  sessionStorage.setItem("chat", id)
  return id
}

export const Words = {
  mounted() {
    this.ears = new AbortController()
    const {signal} = this.ears
    this.el.addEventListener("submit", event => this.send(event), {signal})
    window.addEventListener("keydown", event => this.key(event), {signal})
    underKeyboard(signal)
    this.focus()
  },

  // A question came or went.
  updated() {
    const asks = Boolean(document.getElementById("ask"))
    if (asks === this.asks) return

    this.asks = asks
    if (asks) this.words().blur()
    else this.focus()
  },

  destroyed() {
    this.ears.abort()
  },

  focus() {
    if (!document.getElementById("ask")) openKeyboard()
  },

  words() {
    return this.el.querySelector("textarea")
  },

  // A person can type at once, also after a touch somewhere else on the page.
  key(event) {
    const {key, ctrlKey, metaKey, altKey, isComposing} = event
    if (ctrlKey || metaKey || altKey || isComposing || !writes(event)) return

    if (key !== "Enter") return this.words().focus()
    if (event.shiftKey) return

    event.preventDefault()
    if (!event.repeat) this.el.requestSubmit()
  },

  // The words stay in the field until the app has them.
  send(event) {
    event.preventDefault()
    const words = this.words().value.trim()
    if (words === "" || this.el.querySelector("#send").disabled) return

    this.pushEvent("say", {words}).then(({taken}) => {
      if (taken) this.words().value = ""
    }).catch(() => {})
    // The answer needs the room that the keyboard takes.
    closeKeyboard()
  },
}

// The newest line is in sight, until a person goes back to the older ones. Up and Down do that too.
export const Lines = {
  mounted() {
    this.ears = new AbortController()
    window.addEventListener("keydown", ({key}) => {
      const way = {ArrowUp: -1, ArrowDown: 1}[key]
      if (way) this.el.scrollBy({top: way * this.el.clientHeight / 2})
    }, {signal: this.ears.signal})
    this.atEnd = true
    this.el.addEventListener("scroll", () => {
      const {scrollTop, scrollHeight, clientHeight} = this.el
      this.atEnd = scrollHeight - clientHeight - scrollTop < 8
    }, {passive: true, signal: this.ears.signal})
    // Also when the page gets lower, eg for a keyboard or a card.
    this.size = new ResizeObserver(() => this.toEnd())
    this.size.observe(this.el)
    this.toEnd()
  },

  updated() {
    const lines = this.el.querySelectorAll(".line-person").length
    if (lines !== this.lines) this.atEnd = true
    this.lines = lines
    this.toEnd()
  },

  destroyed() {
    this.ears.abort()
    this.size.disconnect()
  },

  toEnd() {
    if (this.atEnd) this.el.scrollTop = this.el.scrollHeight
  },
}
