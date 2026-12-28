// A page that another site has opened waits before it takes a push (OracWeb.ByHand).
//
// The person can still be busy with that site, and then the next click or the next letters are not for Orac. So each time that
// such a page comes to the front, a click counts after half a second with none, and a key after three seconds with none. Once
// one of them has counted, all others count too, until the page comes to the front again.
//
// app.js names this module first, because nothing else on the page hears of a push that does not count.

import {hasButtons} from "./handheld"
import {inApp} from "./native_app"

// How long after the first one of two quick taps or pushes the second one can come, in milliseconds.
export const TWO_TAPS = 500

// How long a person who types goes on without a look at the page, in milliseconds.
const WITHOUT_A_LOOK = 3_000

// After such a break in their typing, a person has looked at the page.
const LOOKS_UP = 1_000

// No other site can open the page in the app, on the Home Screen of an iPhone or an iPad, or on a handheld with buttons. Inside
// Home Assistant, a page cannot know who has opened it.
const inBrowser =
  !inApp && !navigator.standalone && !hasButtons() && !document.documentElement.classList.contains("in-home-assistant")

// What this tab keeps: how its page waits, the place in its history at which it has left the page, and whether a person has
// followed a link to another site here.
const WAITS = "waits", LEFT = "left", FOLLOWED = "followed"

// A place has the same key when its page loads again. An older browser only says how many places there are.
const place = () => window.navigation?.currentEntry?.key ?? `${history.length}`

// "no":     a person has opened the page by themselves.
// "always": another site has opened the page.
// "once":   the tab has gone back to a page that a person had opened, and another site can have done that. This wait ends for
//           good with the first push that counts.
//
// Orac's page can load itself again, eg after an update (OracWeb.OldPage), and a browser can bring back a tab that it had put
// away. Nobody has opened the page anew then, so it waits as before.
//
// Orac's pages lead to each other by buttons alone. A plain link (`<a href>`) works before this script has run, and then the
// next page would not know that it has to wait.
const howItWaits = () => {
  const type = performance.getEntriesByType("navigation")[0]?.type
  const before = sessionStorage.getItem(WAITS), left = sessionStorage.getItem(LEFT)
  const byHand = document.querySelector("meta[name='by-hand']").content === "yes"

  // A tab that has not left the page has not gone back to it. After a new start, Safari has lost what a tab keeps.
  if (type === "back_forward") return before === "no" && left ? "once" : (before ?? "once")
  // A tab that has kept nothing, or that has left Orac at another place, does not know who has opened this page.
  if (type === "reload" && before && (!left || left === place())) return before
  if (type === "reload") return byHand ? "once" : "always"
  if (document.referrer.startsWith(`${location.origin}/`)) return before ?? "always"
  return byHand ? "no" : "always"
}

// How this page waits, whether a push counts now, and since when it waits.
let waits, counts = true, last

// Dictation, an input method and the window with the emoji use no key. They write where the focus is, and in Chrome also where
// the caret was before.
const leave = () => {
  document.activeElement?.blur()
  getSelection().removeAllRanges()
}

// A link of the chat opens a tab of its own, and the page there can close that tab at any moment. Then Orac comes to the front
// while the person is still busy there. So after such a link, a page that a person has opened by themselves waits as well. But
// its focus stays, and a key that only writes does not wait: a person can come back with a new question.
const waitsSoftly = () => waits === "no" && sessionStorage.getItem(FOLLOWED) !== null

// Whether a key only writes. The chat takes each letter, also with the focus somewhere else. But while a card asks there, or the
// list of the rooms is open, a letter can be a push. Enter sends what is in a field, and only in the text of a file it is a new
// line.
const onlyWrites = ({key, isComposing, target}) => {
  const inField = target.matches("textarea, input[type=text]")
  if (!inField && (!document.getElementById("say") || document.querySelector(".ask, .room-list"))) return false
  if (key === "Enter") return isComposing || target.closest(".file-text") !== null
  return key !== " " || !target.closest("button")
}

// A busy page hears of a push late, so its own time counts. But an iPhone gives some keys a time far in the future.
const timeOf = event => Math.min(event.timeStamp, performance.now())

const begin = () => {
  if (waits === "no" && !waitsSoftly()) return

  counts = false
  last = performance.now()
  if (!waitsSoftly()) leave()
}

const opened = how => {
  waits = inBrowser ? how : "no"
  sessionStorage.setItem(WAITS, waits)
  sessionStorage.removeItem(LEFT)
  begin()
}

const hear = (event, quiet) => {
  if (counts || !event.isTrusted) return

  counts = timeOf(event) - last >= quiet
  if (counts && waits === "once") opened("no")
  if (counts) return

  // Who pushes Enter again and again after a link is heard in the end, and who holds it down is not.
  if (event.type !== "keydown" || event.repeat || !waitsSoftly()) last = performance.now()
  event.stopImmediatePropagation()
  // The other keys of the browser go on, eg Tab and Page Down.
  if (event.type === "click" || (waitsSoftly() && ["Enter", " "].includes(event.key))) event.preventDefault()
}

const hearKey = event => {
  if (!waitsSoftly() || !onlyWrites(event)) return hear(event, WITHOUT_A_LOOK)

  // Who goes on typing as the page comes to the front has not looked at it yet. So the wait begins anew with each letter.
  if (timeOf(event) - last < LOOKS_UP) last = timeOf(event)
}

const on = (type, heard) => window.addEventListener(type, heard, {capture: true})
on("pointerdown", event => hear(event, TWO_TAPS))
on("click", event => hear(event, TWO_TAPS))
// The click of a long push comes after this.
on("pointerup", () => { if (!counts) last = performance.now() })
on("keydown", event => {
  // Cmd+R and the like stay with the browser.
  if (!event.ctrlKey && !event.metaKey && !event.altKey) hearKey(event)
})
on("focusin", event => {
  if (counts || waitsSoftly()) return

  event.stopImmediatePropagation()
  leave()
})

// In the app, the page behind the link is in a browser, and it cannot bring the app to the front.
const follow = ({target}) => { if (!inApp && target.closest("a[target=_blank]")) sessionStorage.setItem(FOLLOWED, "yes") }
on("pointerdown", follow)
on("click", follow)

opened(howItWaits())
// The person sees the page only now.
requestAnimationFrame(begin)
window.addEventListener("focus", begin)
document.addEventListener("visibilitychange", begin)
// Orac has no address with a `#`. One moves the focus, also on a page that is open.
window.addEventListener("hashchange", begin)
window.addEventListener("pagehide", () => sessionStorage.setItem(LEFT, place()))
// The browser has kept the page, and the tab goes back to it. LiveView then loads it again.
window.addEventListener("pageshow", ({persisted}) => persisted && opened(waits === "no" ? "once" : waits))
