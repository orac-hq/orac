// A person drags a room to another place in the settings, by the handle of its row (OracWeb.RoomOrder).
//
// While the finger is down, only the look of the rows changes. When it lets go, the app hears whose place the room takes, and
// the page gets the new order from there. Only the handle holds the finger (`touch-action` in assets/css/app.css), so on any
// other part of a row it scrolls the list.
import {hear, tell} from "./native_app"

// A finger that goes less far than this only taps, in pixels.
const DRAGS = 6

// So near to its edge, a drag scrolls the list, in pixels. At the edge it goes this fast, in pixels for each millisecond.
const EDGE = 60
const SPEED = 0.8

// How long a row slides to its new place, in milliseconds.
const SLIDES = 180

const between = (least, wanted, most) => Math.max(least, Math.min(wanted, most))

// The row is in its new place already, and it looks as if it still went there.
const slide = (row, was) => {
  row.getAnimations().forEach(animation => animation.cancel())
  const now = row.getBoundingClientRect(), x = was.left - now.left, y = was.top - now.top
  if (Math.hypot(x, y) < 1 || matchMedia("(prefers-reduced-motion)").matches) return

  row.animate({transform: [`translate(${x}px, ${y}px)`, "none"]}, {duration: SLIDES, easing: "ease-out"})
}

export default {
  mounted() {
    this.ears = new AbortController()
    const {signal} = this.ears
    const on = (type, heard) => this.el.addEventListener(type, heard, {signal})

    on("pointerdown", event => this.fingerDown(event))
    on("pointermove", event => this.fingerMoves(event))
    on("pointerup", () => this.letGo())
    on("pointercancel", () => this.putBack())
    // The end of a drag is no push on the handle.
    on("click", event => this.dragged && event.stopPropagation())
    // A phone does not always say that a finger has gone (hands.js).
    window.addEventListener("touchend", ({touches}) => touches.length === 0 && this.letGo(), {signal, passive: true})
    hear("fingers", () => this.letGo(), {signal})
  },

  // Something has changed in the house, and the page has drawn the rows again as the app has them.
  updated() {
    if (!this.drag) return

    const {rows} = this.drag, now = this.rows()
    const same = now.length === rows.length && now.every(row => rows.includes(row))
    same ? this.show() : this.putBack()
  },

  disconnected() {
    this.putBack()
  },

  destroyed() {
    this.ears.abort()
    cancelAnimationFrame(this.frame)
  },

  rows() {
    return [...this.el.children]
  },

  // `rows` has each row in the place that it would get, and `inside` says where in its own row the finger is.
  fingerDown({target, button, pointerId, clientX: x, clientY: y}) {
    const handle = target.closest(".handle")
    this.dragged = false
    if (!handle || button !== 0 || this.drag?.over) return

    this.putBack()
    handle.setPointerCapture(pointerId)
    const row = handle.parentElement, {left, top} = row.getBoundingClientRect()
    this.drag = {row, rows: this.rows(), pointerId, from: {x, y}, inside: {x: x - left, y: y - top}}
  },

  fingerMoves({pointerId, clientX: x, clientY: y}) {
    const {drag} = this
    if (drag?.pointerId !== pointerId || drag.over) return

    Object.assign(drag, {x, y})
    if (this.dragged || Math.hypot(x - drag.from.x, y - drag.from.y) < DRAGS) return

    this.dragged = true
    this.js().addClass(drag.row, "dragged")
    this.follow(performance.now())
  },

  // The row goes with the finger, and the list can scroll below it. So each picture needs a look at both.
  follow(before) {
    this.frame = requestAnimationFrame(now => {
      this.scroll(now - before)
      this.draw()
      this.follow(now)
    })
  },

  scroll(time) {
    const list = this.el.parentElement, {top, bottom} = list.getBoundingClientRect(), {y} = this.drag
    const over = Math.max(0, y - bottom + EDGE) - Math.max(0, top + EDGE - y)
    list.scrollTop += between(-1, over / EDGE, 1) * SPEED * time
  },

  // The row stays in the list, and the place that is nearest to it is its place now.
  draw() {
    const {el, drag: {row, rows, inside, x, y}} = this, {left, top} = el.getBoundingClientRect()
    const across = between(0, x - inside.x - left, el.clientWidth - row.offsetWidth)
    const down = between(0, y - inside.y - top, el.clientHeight - row.offsetHeight)
    const far = ({offsetLeft, offsetTop}) => Math.hypot(offsetLeft - across, offsetTop - down)
    const there = rows.reduce((one, other) => far(other) < far(one) ? other : one)
    if (there !== row) this.take(rows.indexOf(there))
    row.style.transform = `translate(${across - row.offsetLeft}px, ${down - row.offsetTop}px)`
  },

  take(place) {
    const {row, rows} = this.drag
    this.rearrange(() => {
      rows.splice(rows.indexOf(row), 1)
      rows.splice(place, 0, row)
      this.show()
    }, row)
    tell("tick")
  },

  show() {
    this.drag.rows.forEach((row, place) => row.style.order = place)
  },

  // Each row slides to its new place, but not the one under the finger.
  rearrange(change, held) {
    const rows = this.rows().filter(row => row !== held).map(row => [row, row.getBoundingClientRect()])
    change()
    rows.forEach(([row, was]) => slide(row, was))
  },

  // The rows keep their places until the app has answered. If it does not take the new order, they go back.
  letGo() {
    const {drag} = this
    if (!drag || drag.over) return
    if (!this.dragged) return this.drag = undefined

    // The click of a mouse comes at once.
    setTimeout(() => this.dragged = false)
    this.draw()
    const {row, rows} = drag, there = this.rows()[rows.indexOf(row)]
    if (there === row) return this.putBack()

    this.end(row)
    drag.over = true
    this.rearrange(() => row.style.transform = "")
    const places = {room: row.dataset.place, there: there.dataset.place}
    this.pushEvent("drop_room", places).catch(() => {}).then(() => this.putBack())
  },

  end(row) {
    cancelAnimationFrame(this.frame)
    this.js().removeClass(row, "dragged")
  },

  // As the app has them.
  putBack() {
    if (!this.drag) return

    this.end(this.drag.row)
    this.rearrange(() => this.rows().forEach(row => row.style.order = row.style.transform = ""))
    this.drag = undefined
  },
}
