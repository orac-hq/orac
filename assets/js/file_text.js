import {around, fieldEars, underKeyboard} from "./writing"

// The text of a file on the page Files (OracWeb.FileScreens).
//
// The browser has this field for itself, so nothing that the app draws takes a letter away. The app hears what a person types,
// and it says when another text comes into the field.
//
// The browser also keeps a text that nobody has saved. So it is there again when the page comes back, eg because a phone threw
// the page away while the person looked at something else.

const unsaved = {
  of: path => JSON.parse(sessionStorage.getItem(`unsaved ${path}`)),
  keep: (path, kept) => sessionStorage.setItem(`unsaved ${path}`, JSON.stringify(kept)),
  forget: path => sessionStorage.removeItem(`unsaved ${path}`),
}

// A person can be on another page by now, with no field any more. A text from the app can have a line that nobody has saved yet.
addEventListener("phx:saved", ({detail: {path}}) => unsaved.forget(path))
addEventListener("phx:text", ({detail: {path, text, mark, unsaved: notSaved}}) => {
  if (notSaved) unsaved.keep(path, {text, mark, over: text})
  else unsaved.forget(path)
})

export default {
  mounted() {
    this.ears = fieldEars()
    const {signal} = this.ears
    this.words = this.el.querySelector("textarea")
    this.mark = this.words.dataset.mark ?? ""
    this.over = this.words.value
    this.words.addEventListener("input", () => this.typed(), {signal})
    this.words.addEventListener("keydown", event => this.save(event), {signal})
    underKeyboard(signal)
    around.visualViewport.addEventListener("resize", () => this.showLine(), {signal})
    this.hear("text", ({text, mark}) => this.fill(text, mark))
    this.hear("saved", ({mark}) => this.mark = mark)
    this.bringBack()
    this.say()
    this.draw()
    const line = this.line(this.el.dataset.line - 1) ?? this.el.querySelector(".wrong, .new")
    line?.scrollIntoView({block: "center"})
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
  },

  hear(event, act) {
    this.handleEvent(event, detail => detail.path === this.el.dataset.path && act(detail))
  },

  // `over` is the text that the person has changed.
  typed() {
    const {over, mark, words: {value: text}} = this
    unsaved.keep(this.el.dataset.path, {text, mark, over})
    this.tell("type", {text})
    this.draw()
  },

  // Lines that Orac has written come before an older text, and not before what a person has typed after them.
  bringBack() {
    const kept = unsaved.of(this.el.dataset.path)
    if (!kept || (this.el.dataset.new && kept.over !== this.over)) return

    this.words.value = kept.text
    this.mark = kept.mark
  },

  // As in any other program with a text.
  save(event) {
    if (event.key !== "s" || !(event.metaKey || event.ctrlKey)) return

    event.preventDefault()
    document.querySelector("#save")?.click()
  },

  say() {
    this.tell("field", {text: this.words.value, mark: this.mark})
  },

  fill(text, mark) {
    this.words.value = this.over = text
    this.mark = mark ?? ""
    this.draw()
  },

  // A copy of the text lies behind the field. It has the numbers and the colours of the lines, and a long line takes as many
  // rows in both.
  draw() {
    const marked = ["wrong", "new"].map(name => [name, this.el.dataset[name].split(" ")])
    const lines = this.words.value.split("\n").map((text, at) => {
      const [look] = marked.find(([, numbers]) => numbers.includes(String(at + 1))) ?? [""]
      return Object.assign(document.createElement("div"), {className: look, textContent: text})
    })
    this.el.querySelector(".text-lines").replaceChildren(...lines)
  },

  // The keyboard takes the lower part of the field away, and the line in which a person writes stays in sight.
  showLine() {
    if (document.activeElement !== this.words) return

    const above = this.words.value.slice(0, this.words.selectionEnd).split("\n").length - 1
    this.line(above).scrollIntoView({block: "nearest"})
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
