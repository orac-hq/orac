// This page inside Home Assistant, where it stands in a frame (ha-panel-app in its frontend).
//
// Home Assistant lets in only the requests of a person with a session there. It is over after 15 minutes without a sign of the
// page around the frame, eg when a computer slept. Then that page gets a new one, but it looks only once a minute, and in the
// moment when the browser says that it goes on after a break. In that moment, its own link is mostly still dead, and then the
// next look comes a minute later. So this page says the same again, until it is back itself.
//
// While nobody sees the page, it says nothing. That page would do nothing for it, and when a person looks again, it hears so
// from the browser.
export const inHomeAssistant = document.documentElement.classList.contains("in-home-assistant")

const frame = inHomeAssistant ? window.frameElement : null

export const goOn = () => {
  if (!document.hidden) frame?.ownerDocument.dispatchEvent(new Event("resume"))
}
