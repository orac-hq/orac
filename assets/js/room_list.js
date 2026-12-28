// The list of the rooms below the name of a room (OracWeb.Screens.room_list). A long push on the name brings it, and hands.js
// knows what a finger does then.
export default {
  mounted() {
    this.ears = new AbortController()
    const {signal} = this.ears
    this.rooms = this.el.querySelector("ul")
    this.rooms.addEventListener("scroll", () => this.shade(), {passive: true, signal})
    window.addEventListener("resize", () => this.fit(), {signal})
    // The keyboard of a phone makes the list short, and a push on the name takes that keyboard away. The window keeps its size then.
    this.height = new ResizeObserver(() => this.shade())
    this.height.observe(this.rooms)
    // A phone can sleep with the list open. A person who comes back wants the page.
    document.addEventListener("visibilitychange", () => this.pushEvent("close_list").catch(() => {}), {signal})
    this.fit()
  },

  updated() {
    this.fit()
  },

  destroyed() {
    this.ears.abort()
    this.height.disconnect()
  },

  // The name of a device can have more than one line, so the list looks where it ends.
  fit() {
    const {top} = this.el.parentElement.getBoundingClientRect()
    const {bottom} = document.querySelector("[data-list=open]").getBoundingClientRect()
    document.documentElement.style.setProperty("--name-ends", `${bottom - top}px`)
    this.shade()
  },

  // An edge of the list can be in the gap between two rooms. So a shade there says that the list goes on. The space for the ring,
  // at both ends of the list, is nothing to scroll to.
  shade() {
    const {scrollTop, scrollHeight, clientHeight} = this.rooms
    const space = parseFloat(getComputedStyle(this.rooms).paddingTop)
    this.look("goes-on-above", scrollTop > space)
    this.look("goes-on", scrollHeight - clientHeight - scrollTop > space)
  },

  look(name, on) {
    const list = this.rooms.parentElement
    if (on) this.js().addClass(list, name)
    else this.js().removeClass(list, name)
  },
}
