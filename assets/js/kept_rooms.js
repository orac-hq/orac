// What this browser keeps about the rooms, as the page Settings has it: those that it does not show (OracWeb.HiddenRooms), and
// their order (OracWeb.RoomOrder).
//
// Both are in cookies, because the app draws the first picture of a page from the request alone. The page asks for the same
// ones each time it connects (app.js).
const kept = name => document.cookie.match(`(?:^|; )${name}=([^;]*)`)?.[1] ?? ""

export const keptRooms = () => ({hidden: kept("hidden"), room_order: kept("room_order")})

export const KeptRooms = {
  updated() {
    const {hidden, roomOrder: room_order} = this.el.dataset
    const changed = Object.entries({hidden, room_order}).filter(([name, value]) => value !== kept(name))
    if (changed.length === 0) return

    changed.forEach(([name, value]) => document.cookie = `${name}=${value}; path=/; samesite=lax`)
    // This one ends with the browser. Each page of the app brings it back with a later end (router.ex), so the browser asks
    // for one at once.
    fetch(location.href)
  },
}
