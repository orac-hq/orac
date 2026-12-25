// The native app around this page (native/apple), if there is one. In a browser, nothing here does anything.
//
// messages.json has each word that the page and the app can say, and what it means. A test of the app compares its own
// words with that list. A word that one side does not know does nothing. So an old app works with a new page, and a new
// app with an old one.
import {from_the_app, from_the_page} from "./messages.json"

const app = window.webkit?.messageHandlers?.orac

const check = (word, words) => {
  if (!(word in words)) throw new Error(`messages.json does not have ${word}`)
}

export const inApp = Boolean(app)

// Which house this page is of (OracWeb.ThisHouse). The page says it each time that it says that it is there.
export const house = JSON.parse(document.querySelector("meta[name='house']").content)

export const tell = (word, more) => {
  check(word, from_the_page)
  app?.postMessage({word, ...(word === "ready" && {house}), ...more})
}

// Some words come from the parts of the page themselves (OracWeb.Screens).
window.addEventListener("app", ({detail: {word}}) => tell(word))

// A word of the app comes as an event of the window.
export const hear = (word, heard, options) => {
  check(word, from_the_app)
  window.addEventListener(`orac:${word}`, ({detail}) => heard(detail), options)
}

// What this app can do, on this device. The style of the page asks for it too, eg with `.can-listen`.
const root = document.documentElement.classList
hear("can", ({words}) => {
  for (const word in from_the_page) root.toggle(`can-${word}`, words.includes(word))
})
export const can = word => root.contains(`can-${word}`)
