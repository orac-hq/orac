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

// No other site can open the page in the app, on the Home Screen of an iPhone or an iPad, or on a handheld with buttons. Inside
// Home Assistant, a page cannot know who has opened it.
const inBrowser =
  !inApp && !navigator.standalone && !hasButtons() && !document.documentElement.classList.contains("in-home-assistant")

// What this tab keeps: how its page waits, and the place in its history at which it has left the page.
const WAITS = "waits", LEFT = "left"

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

// How this page waits, whether a push counts now, and when the last one came that did not.
let waits, counts = true, last

// Dictation, an input method and the window with the emoji use no key. They write where the focus is, and in Chrome also where
// the caret was before.
const leave = () => {
  document.activeElement?.blur()
  getSelection().removeAllRanges()
}

const begin = () => {
  if (waits === "no") return

  counts = false
  last = performance.now()
  leave()
}

const opened = how => {
  waits = inBrowser ? how : "no"
  sessionStorage.setItem(WAITS, waits)
  sessionStorage.removeItem(LEFT)
  begin()
}

const hear = (event, quiet) => {
  if (counts || !event.isTrusted) return

  // A busy page hears of a push late, so its own time counts. But an iPhone gives some keys a time far in the future.
  counts = Math.min(event.timeStamp, performance.now()) - last >= quiet
  if (counts && waits === "once") opened("no")
  if (counts) return

  last = performance.now()
  event.stopImmediatePropagation()
  if (event.type === "click") event.preventDefault()
}

const on = (type, heard) => window.addEventListener(type, heard, {capture: true})
on("pointerdown", event => hear(event, TWO_TAPS))
on("click", event => hear(event, TWO_TAPS))
// The click of a long push comes after this.
on("pointerup", () => { if (!counts) last = performance.now() })
on("keydown", event => {
  // Cmd+R and the like stay with the browser.
  if (!event.ctrlKey && !event.metaKey && !event.altKey) hear(event, WITHOUT_A_LOOK)
})
on("focusin", event => {
  if (counts) return

  event.stopImmediatePropagation()
  leave()
})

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
