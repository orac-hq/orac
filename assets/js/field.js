import {closeKeyboard, fieldEars, underKeyboard, writes} from "./writing"

// A form with one field, for the name of a phone (OracWeb.PhonesLive). The page makes room for a keyboard on the glass, and
// the keyboard goes when a person sends the name. Escape ends the writing first, and only then it leads back (hands.js).
export default {
  mounted() {
    this.ears = fieldEars()
    underKeyboard(this.ears.signal)
    this.el.addEventListener("submit", closeKeyboard)
    window.addEventListener("keydown", event => {
      if (event.key === "Escape" && !event.isComposing && writes(event)) document.activeElement.blur()
    }, {signal: this.ears.signal})
  },

  destroyed() {
    this.ears.abort()
  },
}
