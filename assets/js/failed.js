// The page that comes when Orac answers with an error of its own (OracWeb.ErrorHTML), eg because a part of it has just
// ended.
//
// It asks for the page again until that one comes. Nobody else would: on the Home Screen of a phone there is no button
// for it, and a tablet on the wall can hang there with nobody in front of it.
//
// Each time that Orac fails, its log has one more error. So each wait is twice as long as the one before it, and while
// nobody sees this page, it does not ask.
import {endsIn} from "./ends_in"
import {goOn} from "./inside"
import {sayFromTheStart} from "./lost"

const LONGEST_WAIT = 30_000

// Orac waits up to 30 seconds for a part of its own that gives no answer (Orac.call/2), and only then it fails.
const ANSWER_IN = 35_000

// From this try on, the first page can come in the place of this one. The fault can be in this page alone, eg in that of one
// device, and then a tablet on the wall must not hang there.
const MANY_TRIES = 5

const NO_SESSION = 401

const says = name => document.querySelector(`meta[name='${name}']`).content
const first = says("first-page")

// An address that is no page, eg the one of a form, must get the same words only once. After it comes the first page.
const again = says("again") === "yes"

// With no answer at all, and with an error of Orac or of something in front of it, a page is not there yet.
const isThere = async address => {
  try {
    const asked = {cache: "no-store", redirect: "manual", signal: endsIn(ANSWER_IN)}
    const {status} = await fetch(address, asked)
    if (status === NO_SESSION) goOn()
    return status !== NO_SESSION && status < 500
  } catch {
    return false
  }
}

let tries = 0, endPause

const pause = () =>
  new Promise(over => {
    endPause = over
    setTimeout(over, Math.min(1_000 * 2 ** tries++, LONGEST_WAIT))
  })

// A person who comes back to this page does not wait for the end of a long pause.
document.addEventListener("visibilitychange", () => {
  if (document.hidden) return
  tries = 0
  sayFromTheStart(document.getElementById("lost"))
  endPause()
})

// Whether a page is there now. Then it loads, and it stays the same kind of load, because by_hand.js asks for that.
const load = async () => {
  // Orac hears of the first page before this one. So when it is back in between, this page still comes.
  const firstIsThere = (!again || tries >= MANY_TRIES) && (await isThere(first))
  if (again && (await isThere(location.href))) location.reload()
  else if (firstIsThere) location.replace(first)
  else return false
  return true
}

const comeBack = async () => {
  do await pause()
  while (document.hidden || !(await load()))
}

comeBack()
