// Loads a page of Orac in full only when somebody answers.
//
// On the way from page to page, this page only changes its parts. But LiveView also knows moments in which it loads a page in
// full, eg when a person has pushed `Rooms` after a night, and the link was dead without a sign. It asks nobody before. When
// Orac is away then, the browser shows an error page of its own. Inside Home Assistant, the words "401: Unauthorized" stand in
// the frame when the session of the person is over there. Neither comes back by itself, and on the Home Screen of a phone
// there is no button to load a page again.
//
// So this page stays and says that it is coming back (OracWeb.Screens.lost), until there is an answer. The native app asks
// before each page itself (native/apple). But when nobody answers, it goes back to the page that the person saw last. So this
// page waits there too, and the push of the person is not lost.
//
// A browser without the Navigation API, eg Safari before 26.2, loads at once, as before.
import {goOn} from "./inside"
import {houseAnswers, wait} from "./link"
import {inApp, tell} from "./native_app"

// Home Assistant says 401 without a session, and 502 while Orac starts. Something in front of a house can say 503 or 504.
const NO_SESSION = 401
const NOBODY = [NO_SESSION, 502, 503, 504]

const ANSWER_IN = 2_000

// Most answers come at once, and then the page says nothing. LiveView waits as long before the page says that it lost the link.
const SAYS_IN = 500

// Any small file will do. It changes nothing, and it comes the same way as a page.
const file = document.querySelector("link[rel=icon]").href

// Inside Home Assistant, the pages of the other apps have the same start, and only the rest of the path is their own.
const orac = new URL(".", new URL(document.querySelector("meta[name='live']").content, location)).href

// Where something in front of the house wants a person to sign in, it sends each request to another page. That is an answer too,
// and only a full load shows that page.
const somebodyAnswers = async () => {
  try {
    const asked = {cache: "no-store", redirect: "manual", signal: AbortSignal.timeout(ANSWER_IN)}
    const {status} = await fetch(file, asked)
    if (status === NO_SESSION) goOn()
    return !NOBODY.includes(status)
  } catch {
    return false
  }
}

// The cookies go only to this house (link.js). The app asks for that too, but without them, so it does not notice when the
// connections of the page have died in a sleep. The page would then take a dead one, and nothing would come.
const answers = inApp ? async () => (await houseAnswers()) && somebodyAnswers() : somebodyAnswers

const sayThatItIsLost = () => {
  document.getElementById("lost").removeAttribute("hidden")
  tell("lost")
}

// The load that waits for an answer.
let waits

// The answer is there, so the next load goes on. In Safari, it comes here only after `load` has ended.
let goes = false

// It stays the same kind of load, because by_hand.js asks for that, and so does the way back.
const load = ({url, type}) => {
  goes = true
  if (type === "reload") location.reload()
  else if (type === "replace") location.replace(url)
  else location.href = url
}

const loadOnceSomebodyAnswers = async () => {
  const says = setTimeout(sayThatItIsLost, SAYS_IN)
  for (let tries = 0; !(await answers()); tries++) await new Promise(again => setTimeout(again, wait(tries)))
  clearTimeout(says)
  load(waits)
  waits = undefined
}

const onNavigate = event => {
  const {cancelable, destination, downloadRequest, formData, navigationType: type} = event
  // The link can be back before the answer, and then the person can already be on another page. That one counts.
  if (destination.sameDocument) {
    if (waits && destination.url !== location.href) waits = {type: "reload"}
    return
  }
  if (goes) {
    goes = false
    return
  }
  // A form with its words goes as ever, and so does the way back.
  const isPage = destination.url.startsWith(orac) && !formData && !downloadRequest && type !== "traverse"
  if (!cancelable || !isPage) return

  event.preventDefault()
  const first = !waits
  waits = {url: destination.url, type}
  if (first) loadOnceSomebodyAnswers()
}

window.navigation?.addEventListener("navigate", onNavigate)
