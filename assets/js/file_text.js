import {closeKeyboard, fieldEars, keyboardIsUp, onPhone, openKeyboard, underKeyboard} from "./writing"

// The text of a file on the page Files (OracWeb.FileScreens), and above it the name of a new group, activity or camera.
//
// The browser has these fields for itself, so nothing that the app draws takes a letter away. The app hears what a person
// types, and it says when another text comes into them.
//
// The browser also keeps what nobody has saved. So it is there again when the page comes back, eg because a phone threw the
// page away while the person looked at something else.
//
// `path` is the address of a file that is not there yet. With the first save it gets its own, and the fields stay.

const unsaved = {
  of: path => JSON.parse(sessionStorage.getItem(`unsaved ${path}`)),
  keep: (path, kept) => sessionStorage.setItem(`unsaved ${path}`, JSON.stringify(kept)),
  forget: path => sessionStorage.removeItem(`unsaved ${path}`),
}

// A person can be on another page by now, with no field any more. A text from the app can have a line that nobody has saved yet.
addEventListener("phx:saved", ({detail: {was}}) => unsaved.forget(was))
addEventListener("phx:text", ({detail: {path, text, name, mark, unsaved: notSaved}}) => {
  if (notSaved) unsaved.keep(path, {text, name, mark, over: text})
  else unsaved.forget(path)
})

// Where a letter of a line stands. An empty line has only itself.
const letterOf = (line, at) => {
  if (!line.firstChild) return line

  const letter = new Range()
  letter.setStart(line.firstChild, at)
  letter.setEnd(line.firstChild, at + 1)
  return letter
}

export default {
  mounted() {
    this.ears = fieldEars()
    const {signal} = this.ears
    this.words = this.el.querySelector("textarea")
    this.name = document.querySelector(".its-name")
    this.mark = this.words.dataset.mark ?? ""
    this.over = this.words.value
    for (const field of [this.words, this.name]) {
      field?.addEventListener("input", () => this.typed(), {signal})
      field?.addEventListener("keydown", event => this.key(event), {signal})
    }
    underKeyboard(signal)
    this.size = new ResizeObserver(() => this.showCaret())
    this.size.observe(this.el)
    this.hear("text", detail => this.fill(detail))
    this.hear("saved", detail => this.saved(detail))
    this.bringBack()
    this.say()
    this.draw()
    const line = this.line(this.el.dataset.line - 1) ?? this.el.querySelector(".wrong, .new")
    line?.scrollIntoView({block: "center"})
    // A camera comes with its name, so nobody has to write one.
    if (this.name?.defaultValue === "") openKeyboard()
  },

  updated() {
    this.draw()
  },

  // The app has read the file again by now, and it does not know what is in the field.
  reconnected() {
    this.say()
  },

  destroyed() {
    this.ears.abort()
    this.size.disconnect()
  },

  hear(event, act) {
    this.handleEvent(event, detail => detail.path === this.el.dataset.path && act(detail))
  },

  // `over` is the text that the person has changed.
  typed() {
    const {over, mark, words: {value: text}} = this, name = this.name?.value
    unsaved.keep(this.el.dataset.path, {text, name, mark, over})
    this.tell("type", {text, name})
    this.draw()
    this.showCaret()
  },

  // Lines that Orac has written come before an older text, and not before what a person has typed after them. So does the text
  // of a camera: the older one can be about another camera, which has its file by now.
  bringBack() {
    const kept = unsaved.of(this.el.dataset.path), byOrac = this.el.dataset.new || this.name?.defaultValue
    if (!kept || (byOrac && kept.over !== this.over)) return

    this.words.value = kept.text
    this.mark = kept.mark
    if (this.name) this.name.value = kept.name ?? ""
  },

  // Cmd+S saves, as in any other program with a text. After the name, the keyboard of a phone makes room for the page.
  key(event) {
    const {key, metaKey, ctrlKey, target, isComposing} = event
    const saves = key === "s" && (metaKey || ctrlKey)
    const isNamed = key === "Enter" && target === this.name && !isComposing
    if (!saves && !isNamed) return

    event.preventDefault()
    if (saves) document.querySelector("#save")?.click()
    else target.blur()
  },

  say() {
    this.tell("field", {text: this.words.value, name: this.name?.value, mark: this.mark})
  },

  fill({text, name, mark}) {
    this.words.value = this.over = text
    this.mark = mark ?? ""
    if (this.name) this.name.value = name ?? ""
    this.draw()
  },

  // A word that came between the push and the save went to the older address, where nobody hears it any more.
  //
  // On a phone, the keyboard on the glass lies over what the text makes, so it goes.
  saved({path, was, mark}) {
    this.mark = mark
    if (path !== was) this.say()
    if (onPhone() && keyboardIsUp()) closeKeyboard()
  },

  // A copy of the text lies behind the field. It has the numbers and the colours of the lines, and a long line takes as many
  // rows in both.
  draw() {
    const marked = ["wrong", "new"].map(name => [name, this.el.dataset[name].split(" ")])
    const lines = this.words.value.split("\n").map((text, at) => {
      const [look] = marked.find(([, numbers]) => numbers.includes(String(at + 1))) ?? [""]
      return Object.assign(document.createElement("div"), {className: look, textContent: text})
    })
    // Safari then goes back to the first line.
    const {scrollTop} = this.el
    this.el.querySelector(".text-lines").replaceChildren(...lines)
    this.el.scrollTop = scrollTop
  },

  // The keyboard takes the lower part of the field away, and so does a message. The row in which a person writes stays in
  // sight. A long line has many rows, so it is the letter that counts. A browser does this too, but Safari only for some
  // letters.
  showCaret() {
    if (document.activeElement !== this.words) return

    const above = this.words.value.slice(0, this.words.selectionEnd).split("\n")
    const letter = letterOf(this.line(above.length - 1), Math.max(0, above.at(-1).length - 1)).getBoundingClientRect()
    const field = this.el.getBoundingClientRect(), edge = parseFloat(getComputedStyle(this.el).paddingTop)
    const below = letter.bottom + edge - field.bottom, before = field.top + edge - letter.top
    if (below > 0) this.el.scrollTop += below
    else if (before > 0) this.el.scrollTop -= before
  },

  // The line with so many others above it.
  line(above) {
    return this.el.querySelector(".text-lines").children[above]
  },

  // Without the app a word goes nowhere. The field says it again when the link is back.
  tell(event, words) {
    this.pushEvent(event, {path: this.el.dataset.path, ...words}).catch(() => {})
  },
}
