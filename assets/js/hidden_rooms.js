// The rooms that this browser does not show, as the page Settings has them (OracWeb.HiddenRooms).
//
// They are in a cookie, because the app draws the first picture of a page from the request alone. The page asks for the same
// rooms each time it connects (app.js).
export const hiddenRooms = () => document.cookie.match(/(?:^|; )hidden=([^;]*)/)?.[1] ?? ""

export const HiddenRooms = {
  updated() {
    const {hidden} = this.el.dataset
    if (hidden === hiddenRooms()) return

    document.cookie = `hidden=${hidden}; path=/; samesite=lax`
    // This one ends with the browser. Each page of the app brings it back with a later end (router.ex), so the browser asks
    // for one at once.
    fetch(location.href)
  },
}
