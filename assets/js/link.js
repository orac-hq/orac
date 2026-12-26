// The websocket between a page and the app.
import {goOn} from "./inside"
import {house, inApp} from "./native_app"

// The last word of the app, or the moment after it when the page came into sight again. By the time of day,
// because the other clocks of a page can stand still while a phone sleeps.
let since

document.addEventListener("visibilitychange", () => {
  if (document.hidden) return
  if (since) since = Date.now()

  // A phone that was asleep can find its link dead, and then it opens a new one. So the page says again from the start that
  // it is coming back, and not at once that the connection is down (OracWeb.Screens.lost). The lines start when they show.
  const lost = document.getElementById("lost")
  if (lost.hidden) return
  lost.hidden = true
  lost.getBoundingClientRect()
  lost.hidden = false
})

// For the log of the app: how long a person saw this page without the app before this link, in milliseconds.
// The first link of a page has no such gap.
export const gap = () => (since ? {gap: Date.now() - since} : {})

// Each new try waits longer, up to one second, so a page is back as soon as the app is. A link counts only when the app
// has said a word on it: Home Assistant accepts each link to its sidebar, also while Orac is away.
export const wait = tries => [10, 50, 100, 150, 200, 250, 500][tries] ?? 1_000

let tries = 0
export const pause = () => wait(tries++)

// Inside Home Assistant, each link ends with the code for "all is done", also when Orac only starts again. LiveView takes
// that code for the wish of the app: it stays away for 5 to 10 seconds, and then it loads the page again, also when nobody
// answers. Orac never wishes that. So LiveView hears of a lost link in its place, and tries again.
const NORMAL = 1000
const LOST = 1006

// At home, a link opens in some milliseconds. When nobody answers, eg while the computer of the app starts again, a browser
// can wait for a link for minutes, and the page tries no other one in that time. So the page gives up each link that is
// not open after this time, and then it tries again. The time is not shorter, because Chrome holds back each new link for up to
// 5 seconds, once many have failed.
const OPEN_IN = 5_000

class Link extends WebSocket {
  constructor(...args) {
    super(...args)
    setTimeout(() => this.readyState === WebSocket.CONNECTING && super.close(), OPEN_IN)
    this.addEventListener("message", () => {
      since = Date.now()
      tries = 0
    })
  }

  set onclose(tell) {
    super.onclose =
      tell &&
      (end => {
        goOn()
        tell(end.code === NORMAL ? new CloseEvent("close", {code: LOST}) : end)
      })
  }

  // When the app gives no sign of life in time, Phoenix closes the link and opens a new one. Sometimes the old link was only
  // slow, and then the app still confirms the end of it. Nobody has to hear that. Phoenix looks for the end on its own
  // (waitForSocketClosed in socket.js).
  close(code, reason) {
    this.onclose = null
    super.close(code, reason)
  }
}

// A phone can come into another network with this page open, and there another computer can have the address of the house. So
// in the native app the page asks which house answers before it opens a link, as the app itself does before each page
// (native/apple). No cookie goes with the question. Without the answer of this house there is no link, and the page tries
// again.
//
// The Wi-Fi of a phone in a pocket can need a moment.
const ANSWER_IN = 2_000

export const houseAnswers = async () => {
  const signal = AbortSignal.timeout(ANSWER_IN)
  try {
    const answer = await fetch("/app/house", {headers: {"x-orac-app": "1"}, credentials: "omit", cache: "no-store", signal})
    return (await answer.json()).id === house.id
  } catch {
    return false
  }
}

// For Phoenix, the link is there from the question on (connection.js).
class AskedLink {
  constructor(...way) {
    houseAnswers().then(yes => {
      if (this.ended) return
      if (yes) this.open(way)
      else {
        this.ended = true
        this.onclose(new CloseEvent("close", {code: LOST}))
      }
    })
  }

  open(way) {
    this.link = new Link(...way)
    this.link.binaryType = this.binaryType
    for (const heard of ["onopen", "onmessage", "onerror", "onclose"]) this.link[heard] = event => this[heard](event)
  }

  get readyState() {
    return this.link?.readyState ?? (this.ended ? WebSocket.CLOSED : WebSocket.CONNECTING)
  }

  get bufferedAmount() {
    return this.link?.bufferedAmount ?? 0
  }

  send(words) {
    this.link.send(words)
  }

  close(code, reason) {
    this.ended = true
    this.link?.close(code, reason)
  }
}

export default inApp ? AskedLink : Link
