// The two lines of a page that has lost Orac (OracWeb.Screens.message): first that it is coming back, and some seconds
// later that the connection is down. They start when they show. So when a person comes back to such a page, it shows
// them from the start.
export const sayFromTheStart = lost => {
  lost.hidden = true
  lost.getBoundingClientRect()
  lost.hidden = false
}
