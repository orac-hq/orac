import {closeKeyboard, fieldEars, underKeyboard} from "./writing"

// The name of a new room, on the card that asks where a device is (OracWeb.SetUpScreens.card). The field comes in the place of
// the answers. Only the browser knows that, because an iPhone opens its keyboard only for the push itself.
export default {
  mounted() {
    this.name = this.el.querySelector("input")
    this.el.addEventListener("name_room", () => this.open())
    this.el.addEventListener("submit", event => this.send(event))
    // The button A of the handheld goes through the app.
    this.handleEvent("name_room", () => this.open())
  },

  destroyed() {
    this.ears?.abort()
  },

  open() {
    this.ears?.abort()
    this.ears = fieldEars()
    const {signal} = this.ears
    underKeyboard(signal)
    window.addEventListener("keydown", event => this.key(event), {capture: true, signal})
    this.before = document.activeElement
    this.js().setAttribute(this.el, "data-open", "")
    this.name.focus()
  },

  close() {
    this.ears.abort()
    this.js().removeAttribute(this.el, "data-open")
    this.before.focus({preventScroll: true})
  },

  key(event) {
    const {key, code, ctrlKey, metaKey, altKey, isComposing, target} = event
    if (code === "Pause" || (key === "Escape" && !isComposing)) {
      // The answers come back. Else the same push would also close the card.
      event.preventDefault()
      event.stopPropagation()
      this.close()
    } else if (key.length === 1 && !ctrlKey && !metaKey && !altKey && !target.closest("button")) {
      // A person can type at once, also after a touch somewhere else on the page.
      this.name.focus()
    }
  },

  // The name stays in the field. When it did not work, a person can change it.
  send(event) {
    event.preventDefault()
    const name = this.name.value.trim()
    if (name === "") return

    this.pushEvent("name_room", {device: this.el.dataset.device, name}).catch(() => {})
    closeKeyboard()
  },
}
