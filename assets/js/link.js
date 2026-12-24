// The websocket between a page and the app.

// The last word of the app, or the moment after it when the page came into sight again. By the time of day,
// because the other clocks of a page can stand still while a phone sleeps.
let since

document.addEventListener("visibilitychange", () => {
  if (document.hidden) return
  if (since) since = Date.now()

  // A phone that was asleep can find its link dead, and then it opens a new one. So the page says again from the start that
  // it is coming back, and not at once that the connection is down (OracWeb.Screens.lost). The lines start when they show.
  const lost = document.getElementById("lost")
  if (!lost || lost.hidden) return
  lost.hidden = true
  lost.getBoundingClientRect()
  lost.hidden = false
})

// For the log of the app: how long a person saw this page without the app before this link, in milliseconds.
// The first link of a page has no such gap.
export const gap = () => (since ? {gap: Date.now() - since} : {})

// When the app gives no sign of life in time, Phoenix closes the link and opens a new one. Sometimes the old
// link was only slow, and then the app still confirms the end of it. LiveView takes that for the wish of the
// app: it stays away for 5 to 10 seconds, and then it loads the page again. So nobody hears the end of a
// link that the page closes itself. Phoenix looks for that end on its own (waitForSocketClosed in socket.js).
export default class Link extends WebSocket {
  constructor(...args) {
    super(...args)
    this.addEventListener("message", () => (since = Date.now()))
  }

  close(code, reason) {
    this.onclose = null
    super.close(code, reason)
  }
}
