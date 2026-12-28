import {TWO_TAPS} from "./by_hand"
import {can, hear, tell} from "./native_app"
import {closeKeyboard, fieldEars, keyboardIsUp, openKeyboard, underKeyboard, writes} from "./writing"

// The words that a person types or says to Orac (OracWeb.Chat), and the lines of the chat.

// The chat of this tab. The app keeps the chat, so it is still there after a phone slept. Nobody can guess
// the id, so nobody reads the chat of another screen.
export const ownChat = () => {
  const id = sessionStorage.getItem("chat") ?? [...crypto.getRandomValues(new Uint8Array(16))].map(byte => byte.toString(16).padStart(2, "0")).join("")
  sessionStorage.setItem("chat", id)
  return id
}

// Whether the last push was the one on the microphone of a page. Then a person speaks as soon as the chat is there.
let microphonePushed = false
window.addEventListener("click", ({target}) => { microphonePushed = Boolean(target.closest("#page-chat")) }, {capture: true})

const isAsking = () => Boolean(document.getElementById("ask"))

// A question can be longer than the page, eg with everything that Orac puts on the shopping list.
const longQuestion = () => {
  const question = document.getElementById("ask-what")
  if (question && question.scrollHeight - question.clientHeight > 1) return question
}

export const Words = {
  mounted() {
    this.ears = fieldEars()
    const {signal} = this.ears
    this.el.addEventListener("submit", event => this.send(event), {signal})
    this.microphone().addEventListener("click", () => this.listens ? this.stop() : this.listen(), {signal})
    // A person who types does not speak.
    this.words().addEventListener("focus", () => this.stop(), {signal})
    window.addEventListener("keydown", event => this.key(event), {signal})
    hear("heard", heard => this.heard(heard), {signal})
    hear("leave", () => history.back(), {signal, once: true})
    underKeyboard(signal)
    this.asks = isAsking()
    this.sent = -Infinity
    tell("chat")
    if (microphonePushed && can("listen")) this.listen()
    microphonePushed = false
    this.focus()
  },

  // A question came or went.
  updated() {
    const asks = isAsking()
    if (asks === this.asks) return

    this.asks = asks
    if (asks) this.words().blur()
    else this.focus()
  },

  destroyed() {
    this.stop()
    this.ears.abort()
  },

  focus() {
    if (!this.listens && !isAsking()) openKeyboard()
  },

  words() {
    return this.el.querySelector("textarea")
  },

  microphone() {
    return this.el.querySelector("#listen")
  },

  // The app around this page listens, and writes down what it hears. Only a person sends it to Claude.
  listen() {
    this.words().blur()
    this.listens = true
    tell("listen", {names: JSON.parse(this.el.dataset.names)})
  },

  stop() {
    if (this.listens) tell("stop")
    this.show(false)
  },

  // The phone can also stop by itself. What it has heard stays in the field. Words that come later than the end belong to
  // nothing any more.
  heard({words, listens}) {
    if (!this.listens) return

    this.show(listens)
    if (words) this.words().value = words
    this.words().scrollTop = this.words().scrollHeight
  },

  show(listens) {
    this.listens = listens
    this.microphone().ariaPressed = listens
    document.documentElement.classList.toggle("listens", listens)
  },

  // A person can type at once, also after a touch somewhere else on the page.
  key(event) {
    const {key, ctrlKey, metaKey, altKey, isComposing} = event
    if (ctrlKey || metaKey || altKey || isComposing || !writes(event)) return

    if (key === "Escape") return this.words().blur()
    if (key !== "Enter") return this.words().focus()
    // With Shift it is a new line. A keyboard on the glass puts Shift down by itself after a sentence, so there it says nothing.
    if (event.shiftKey && !keyboardIsUp()) return

    event.preventDefault()
    if (!event.repeat) this.el.requestSubmit()
  },

  // The words stay in the field until the app has them. While Orac answers, Stop is there in the place of Send. An Enter with
  // no words pushes it, but not the second one of a person who pushes twice.
  send(event) {
    event.preventDefault()
    const words = this.words().value.trim(), stop = this.el.querySelector("#stop")
    if (words === "" && performance.now() - this.sent > TWO_TAPS) stop?.click()
    if (words === "" || stop) return

    this.stop()
    this.pushEvent("say", {words}).then(({taken}) => {
      if (!taken) return
      this.words().value = ""
      this.sent = performance.now()
    }).catch(() => {})
    // The answer needs the room that the keyboard takes.
    closeKeyboard()
  },
}

// The newest line is in sight, until a person goes back to the older ones. Up and Down do that too, but they scroll a long
// question first. A long answer stays at its first line, because a person reads it from there. Somebody who goes on to its end
// has the newest line in sight again. While the list of the rooms is open, the two are for that.
//
// The lower edge can be in a gap between two lines. So a shade there says that the lines go on.
export const Lines = {
  mounted() {
    this.ears = new AbortController()
    const {signal} = this.ears
    window.addEventListener("keydown", ({key}) => {
      const way = {ArrowUp: -1, ArrowDown: 1}[key], part = longQuestion() || this.el
      if (way && !document.querySelector(".room-list")) part.scrollBy({top: way * part.clientHeight / 2})
    }, {signal})
    this.el.addEventListener("scroll", () => { this.scrolled(); this.shade() }, {passive: true, signal})
    // Also when the page gets lower, eg for a keyboard or a card.
    this.size = new ResizeObserver(() => {
      this.height = this.el.clientHeight
      this.follow()
    })
    this.size.observe(this.el)
    this.updated()
  },

  // After new words of a person comes a new answer.
  updated() {
    const asked = this.asked().length
    if (asked !== this.before) this.to = "answer"
    this.before = asked
    this.follow()
  },

  destroyed() {
    this.ears.abort()
    this.size.disconnect()
  },

  asked() {
    return [...this.el.querySelectorAll(".line-person")]
  },

  atEnd() {
    const {scrollTop, scrollHeight, clientHeight} = this.el
    return scrollHeight - clientHeight - scrollTop < 8
  },

  scrolled() {
    const {el, put} = this
    // While the page gets lower or higher, the lines scroll too, and no person did that.
    if (el.clientHeight !== this.height) return

    if (Math.abs(el.scrollTop - put.top) < 1) this.to = put.to
    else this.to = this.atEnd() ? "end" : undefined
  },

  shade() {
    const goesOn = !this.atEnd()
    if (goesOn === this.goesOn) return

    this.goesOn = goesOn
    if (goesOn) this.js().addClass(this.el, "goes-on")
    else this.js().removeClass(this.el, "goes-on")
  },

  // The browser goes no further than to the end. So a short answer has its last line in sight.
  follow() {
    const {el, to} = this, answer = this.asked().at(-1)?.nextElementSibling
    if (to) {
      el.scrollTop = to === "answer" && answer ? answer.offsetTop - el.firstElementChild.offsetTop : el.scrollHeight
      this.put = {top: el.scrollTop, to}
    }
    this.shade()
  },
}
