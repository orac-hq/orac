// The push on "Copy" (OracWeb.FileScreens). A browser gives its clipboard only to a page with https, and a house has http. This
// older way works with both. The lines stay marked, so a person sees what they have now, and can still copy them by hand.
addEventListener("copy-lines", ({target}) => {
  getSelection().selectAllChildren(target)
  document.execCommand("copy")
})
