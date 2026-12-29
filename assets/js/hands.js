// Tells the app what a person's hands do, and lights up the part that they press.
//
// A button of the handheld, or a key of any keyboard, goes to the app by its code. The app decides what
// it means (lib/orac_web/buttons.ex). A finger on a key of the remote goes by the name of the key.
//
// The app hears one press and one release, however long the person holds on: it repeats a held key
// by itself. But a release can get stuck on its way. So while a person holds a key that repeats, the page
// says again and again that it is still down, and without that word the app repeats no more
// (Orac.House.still_down).
//
// The press and the release also bring a time for the log of the app, in milliseconds by the clock of this screen. So the log
// shows what was slow: the screen, or the way to the app. A press says how `late` the page heard it, and a
// release says how long it was `held`. A release that the page made itself has no `held`: nobody told the
// page of the end.

// How long a card stays over the keys, in milliseconds.
const CARD_STAYS = 5_000

// How often the page says that a key is still down, in milliseconds. The first word must come before the
// first repeat, and one word allows two repeats (Orac.House).
const STILL = 300

// What a finger pushes: a button, or a tile with a box for a tick.
const PARTS = "button:enabled, label.tile"

// How long a push outside the page can wait for its question, in milliseconds.
const ASK_WAITS = 60_000

// How long a person holds the name of a room until the list of the rooms comes, in milliseconds.
const HOLDS = 500

import {TWO_TAPS} from "./by_hand"
import {hear, tell} from "./native_app"
import {byTab, leadsOn, pointsBy, pushesHere} from "./tab"
import {writes} from "./writing"

// A person pushed a key outside the page, eg on the Lock Screen, and it needs a yes. The native app says that as soon as the
// page is there, and then the page can still be without its link to Orac. A link that has died does not say so at once
// either. So the page keeps the push until Orac has heard of it.
let outside
hear("ask", push => outside = {push, until: Date.now() + ASK_WAITS})

export default {
  mounted() {
    this.down = new Map()
    // The part under each finger, from the moment that it goes down until its click.
    this.fingers = new Map()
    this.question = {at: -Infinity}
    this.ears = new AbortController()
    const on = (type, heard, options) => window.addEventListener(type, heard, {...options, signal: this.ears.signal})

    on("keydown", event => this.buttonDown(event))
    on("keyup", event => this.buttonUp(event))
    on("pointerdown", event => this.fingerDown(event))
    on("pointermove", event => this.fingerMoves(event))
    on("pointerup", event => this.letGo(event.pointerId, event))
    on("pointercancel", event => this.fingerGone(event.pointerId, event))
    on("mousedown", event => this.keepFocus(event))
    on("click", event => this.click(event), {capture: true})
    // A phone does not always send the pointerup of a finger, and its key would go on. So the page also
    // listens for the last finger that leaves the glass.
    const glass = event => event.touches.length === 0 && this.letFingersGo(event)
    on("touchend", glass, {passive: true})
    on("touchcancel", glass, {passive: true})
    // The native app sees each finger too, and it always knows when the last one has gone. The page itself can hear that a
    // little later. So a finger that went down the list of the rooms waits for the page: only that knows if it means a room.
    hear("fingers", () => this.letFingersGo(undefined, ({slides}) => !slides), {signal: this.ears.signal})
    hear("ask", () => this.ask(), {signal: this.ears.signal})
    // A window that loses the keyboard does not hear a button come up.
    on("blur", () => this.letAllGo())
    on("contextmenu", event => this.menu(event))
    // The card with a question came, or it goes (question_card of OracWeb.Screens, and card of OracWeb.SetUpScreens). Or the list
    // of the rooms goes.
    on("question", ({target: {id, firstElementChild: card}}) =>
      this.question = {at: performance.now(), card: card.getBoundingClientRect(), wasList: id === "room-list"})
    on("list", () => this.listCame())
    on("back", ({target, detail: {dispatcher: question}}) => this.back(question, target))

    this.handleEvent("show", ({id}) => document.getElementById(id)?.scrollIntoView({block: "nearest"}))
    this.handleEvent("card", ({id}) => this.showCard(id))
    this.handleEvent("point", () => this.point())
    // Only the native app has a page for a camera, and only there its tile has a push (OracWeb.AppCameras).
    this.handleEvent("camera", ({id}) => tell("camera", {id}))
    this.ask()
  },

  reconnected() {
    this.ask()
  },

  disconnected() {
    this.letAllGo()
    this.fingers.clear()
  },

  destroyed() {
    this.letAllGo()
    this.ears.abort()
  },

  ask() {
    if (!outside || Date.now() > outside.until) return
    this.pushEvent("ask", outside.push).then(() => outside = undefined).catch(() => {})
  },

  buttonDown(event) {
    if (leadsOn(event)) return

    const {code, repeat, ctrlKey, metaKey, altKey} = event
    // Cmd+R and the like stay with the browser. A keyboard on the glass can give no code at all.
    if (ctrlKey || metaKey || altKey || !code || !this.el.dataset.codes.split(" ").includes(code)) return

    // A button that opened the chat can still be down, and it writes nothing.
    if (this.down.has(code)) return event.preventDefault()
    if (writes(event)) return
    if (pushesHere(event)) return this.pushHere(event)

    // Else Enter would also push the button that a finger touched last.
    event.preventDefault()
    if (repeat) return
    // That list lay over the whole page, and the person has not seen yet what is there now.
    if (this.question.wasList && this.justAsked()) return

    const parts = [...document.querySelectorAll(`[data-codes~="${code}"]:enabled`)]
    // This would push what has the ring now, and the person has not seen that yet.
    const unseen = (byTab() || this.justAsked()) && parts.some(part => "ring" in part.dataset)
    // From now on a person looks for the ring, also on a screen that shows none (assets/css/app.css). Up and Down scroll the
    // chat, which has no ring, and there the place of Tab stays.
    if (!byTab() || parts.length > 0 || document.querySelector("[data-ring]")) pointsBy("keys")
    if (unseen) return

    // The app can be ahead of the page. So it hears which card about a new device the person saw, or the list of the rooms.
    const question = document.querySelector("[data-question]")?.dataset.question ?? null
    this.press(code, parts, {down: "button_down", up: "button_up", payload: {code, question}}, event)
  },

  // Tab has led a person to this part. The browser itself opens a link. A key of a remote goes down and up with the key of the
  // keyboard, and any other part gets a click.
  pushHere(event) {
    const part = document.activeElement, again = event.repeat || this.justAsked()
    if (part.matches("a") && !again) return

    event.preventDefault()
    if (again || !part.matches("button:enabled")) return

    this.press(event.code, [part], this.told(part), event)
    if (!part.dataset.key && !this.down.get(event.code).hold) part.click()
  },

  buttonUp(event) {
    const {hold, parts} = this.down.get(event.code) ?? {}
    if (parts) event.preventDefault()
    this.letGo(event.code, event)
    // It was a short push on the name of a room.
    if (hold) parts[0].click()
  },

  // Whether the card with a question came or went just now. A person who taps or pushes twice means the same part both times.
  // So the second one is no answer, and no push of what was below the card.
  justAsked() {
    return performance.now() - this.question.at < TWO_TAPS
  },

  // Whether this tap is one of those. After a card has come, each tap is, because one beside the card takes it away again. After
  // it has gone, only one in its place is.
  tooSoon({clientX: x, clientY: y}) {
    if (!this.justAsked()) return false
    if (document.querySelector(".ask")) return true

    const {left, right, top, bottom} = this.question.card
    return x >= left && x <= right && y >= top && y <= bottom
  },

  // A person who went on to another part does not come back.
  back(question, part) {
    if (question.contains(document.activeElement)) part.focus({preventScroll: true})
  },

  // The page can change under a finger. A part that comes there after the finger went down gets no push.
  click(event) {
    const byFinger = event.detail > 0
    // The browser itself clicks on the box of such a tile, after the click on the tile.
    if (!byFinger || event.target.type === "checkbox") return

    const part = event.target.closest(PARTS)
    if (this.fingers.size === 0 && !this.tooSoon(event)) return this.clickAlone(part, event)

    const down = [...this.fingers].filter(([, id]) => id === part?.id)
    down.forEach(([pointerId]) => this.fingerGone(pointerId, event))
    if (down.length > 0) {
      // A key gave its tick when the finger went down.
      if (part && !part.dataset.key) tell("tick")
      return
    }

    event.stopPropagation()
    // Else the browser would still send a form, or set a tick.
    event.preventDefault()
    this.fingers.clear()
  },

  // A phone does not always tell the page that a finger went down. Its click then does the whole work, and
  // a key gets a short press.
  clickAlone(part, event) {
    if (!part) return this.point()

    tell("tick")
    this.letFingersGo()
    const by = Symbol("a click")
    this.press(by, [part], this.told(part), event)
    setTimeout(() => this.letGo(by), 100)
  },

  fingerDown(event) {
    const {target, button, pointerId, isPrimary} = event
    pointsBy("finger")
    if (isPrimary) this.firstFinger()
    if (this.tooSoon(event)) return this.fingers.set(pointerId, null)

    const part = target.closest(PARTS)
    this.fingers.set(pointerId, part?.id)
    if (button !== 0) return
    if (!part) return this.point()

    // A finger that slides off a key still ends in a release.
    if (part.dataset.key) {
      part.setPointerCapture(pointerId)
      tell("tick")
    }
    this.press(pointerId, [part], this.told(part), event)
  },

  // The list of the rooms came. Who taps or pushes the name twice wants the list, so the second time does not take it away
  // again. But no push after a long one is a second one.
  listCame() {
    this.fingers.forEach((_part, by) => this.fingers.set(by, null))
    if ([...this.down.values()].some(({slides}) => slides)) return

    this.question = {at: performance.now(), card: document.getElementById("list-key").getBoundingClientRect()}
  },

  // A person has held the name of a room, or the arrow before it. So the end of this push is no push. But the finger can go down
  // to a room first.
  openList(by) {
    Object.assign(this.down.get(by), {hold: undefined, slides: true})
    if (this.fingers.has(by)) this.fingers.set(by, null)
    tell("tick")
    this.tell("open_list")
  },

  // A finger that leaves the name before the list is there does not hold it any more. After that, the room below the finger
  // lights up.
  fingerMoves({pointerId, clientX: x, clientY: y}) {
    const was = this.down.get(pointerId)
    if (!was?.hold && !was?.slides) return

    const below = document.elementFromPoint(x, y), part = below?.closest("button")
    if (was.slides) return this.slideTo(was, part?.matches(".room-list *") ? [part] : [])
    if (was.parts[0].closest("[data-list]")?.contains(below)) return

    clearTimeout(was.hold)
    was.hold = undefined
  },

  // After a touch, the browser also makes the events of a mouse, and they give the focus to the part where the finger went down.
  // But while the list is there, a screen reader has to begin at the open room.
  keepFocus(event) {
    if (event.target.closest("[data-list=open]")) event.preventDefault()
  },

  slideTo(was, parts) {
    if (parts[0] === was.parts[0]) return

    was.parts.forEach(part => this.js().removeClass(part, "pressed"))
    parts.forEach(part => this.js().addClass(part, "pressed"))
    was.parts = parts
    if (parts.length > 0) tell("tick")
  },

  // A long press holds a key. It must not open the menu of the browser. A person can copy a word out of a message or the chat.
  // On the name of a room, the right button of a mouse brings the list too.
  menu(event) {
    if (event.target.closest("textarea, .says-what, .line-person, .line-claude")) return

    event.preventDefault()
    if (!event.target.closest("[data-list=closed]")) return

    this.fingers.forEach((_part, by) => this.fingers.set(by, null))
    this.tell("open_list")
  },

  // The first finger on the glass. Any older one is gone, also when the page did not hear it go. Its key goes
  // up before the new one goes down, because the app takes no press of a key that is still down.
  firstFinger() {
    this.fingers.clear()
    this.letFingersGo()
  },

  // It gave its click, or the browser took it for itself, eg to scroll.
  fingerGone(pointerId, event) {
    this.fingers.delete(pointerId)
    this.letGo(pointerId, event)
  },

  // What the app hears of a finger on this part. Only a key hears both ends of it. The click pushes any
  // other part.
  told({dataset: {key}}) {
    return key ? {down: "press", up: "release", payload: {key}} : {}
  },

  // A person tried a part that does nothing now. Some pages have a card that says why, eg while nothing runs in a room or
  // while something is away (OracWeb.Screens). Its sign knocks twice. An open question comes first. So does the line that lies
  // over a page without the app: a push there is for a part below it, and the card would give another reason.
  point() {
    const why = document.querySelector("[data-why]")
    if (why && !document.querySelector(".ask, .room-list, #lost:not([hidden])")) this.showCard(why.id)
  },

  // The app shows a card too, eg when a device did not take a key (OracWeb.Screens.not_taken). By the time
  // that it asks, the card can be gone. All cards have one place, so the new one takes the place of the last one.
  showCard(id) {
    const card = document.getElementById(id), up = "translateY(-0.5rem)"
    if (!card) return

    this.hideCard()
    this.js().removeAttribute(card, "hidden")
    card.querySelector("span, svg")?.animate({transform: ["none", up, "none", up, "none"]}, 500)
    clearTimeout(this.card)
    this.card = setTimeout(() => this.hideCard(), CARD_STAYS)
  },

  hideCard() {
    document.querySelectorAll(".card:not(.stays)").forEach(card => this.js().setAttribute(card, "hidden", ""))
  },

  press(by, parts, {down, up, payload}, {timeStamp}) {
    if (parts.length > 0) this.hideCard()
    const repeats = down && parts.some(part => "repeats" in part.dataset)
    const still = repeats && setInterval(() => this.tell("still", payload), STILL)
    const holds = !down && parts.some(part => part.closest("[data-list=closed]"))
    const hold = holds && setTimeout(() => this.openList(by), HOLDS)
    this.down.set(by, {parts, up, payload, still, hold, since: timeStamp})
    parts.forEach(part => this.js().addClass(part, "pressed"))
    if (down) this.tell(down, {...payload, late: Math.round(performance.now() - timeStamp)})
  },

  // `event` is what ended it. Without one, the page lets go by itself.
  letGo(by, event) {
    const was = this.down.get(by)
    if (!was) return

    this.down.delete(by)
    clearInterval(was.still)
    clearTimeout(was.hold)
    was.parts.forEach(part => this.js().removeClass(part, "pressed"))
    const time = event && {held: Math.round(event.timeStamp - was.since)}
    if (was.up) this.tell(was.up, {...was.payload, ...time})
    // The finger that has brought the list goes up on a room.
    if (was.slides && ["pointerup", "touchend"].includes(event?.type)) was.parts.find(part => part.matches(".room-list *"))?.click()
  },

  // A button of the handheld is in the same list, by its code. A person can hold it while a finger comes and goes.
  letFingersGo(event, goes = () => true) {
    [...this.down].filter(([by, was]) => typeof by !== "string" && goes(was)).forEach(([by]) => this.letGo(by, event))
  },

  letAllGo() {
    [...this.down.keys()].forEach(by => this.letGo(by))
  },

  // Without the app a press goes nowhere, and the page says that by itself (OracWeb.Screens.lost).
  tell(event, payload) {
    this.pushEvent(event, payload).catch(() => {})
  },
}
