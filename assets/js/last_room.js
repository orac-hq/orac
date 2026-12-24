// The room that this screen used last, so that the home page opens in it.
//
// It is in a cookie, because the app draws the first picture of a page from the request alone. But all the
// pages of a browser share their cookies, and two of them can be in two rooms. So each page also keeps its
// own room, and asks for that one each time it connects (app.js). With the cookie alone, a page that loses
// the app and finds it again could open in the room of the other page, and a key would go to that room.
export const ownRoom = () =>
  sessionStorage.getItem("room") ?? document.querySelector("[data-room]")?.dataset.room

export const LastRoom = {
  mounted() {
    this.keep()
  },

  updated() {
    this.keep()
  },

  // A change in the house also comes here. It is no use of a room, so it does not write the cookie.
  keep() {
    const {room} = this.el.dataset
    if (room === this.room) return

    this.room = room
    sessionStorage.setItem("room", room)
    // A person can name a room with any letters, eg "Küche". A cookie takes only plain ones.
    document.cookie = `room=${encodeURIComponent(room)}; path=/; max-age=31536000; samesite=lax`
  },
}
