// Draws the picture that an iPhone shows from the push on the icon until the page is there.
//
// Without it, the screen is white for that time. An iPhone takes only a picture of exactly the size of its
// screen, and it takes it when a person adds the page to the Home Screen.
export const drawStart = async () => {
  const icon = new Image()
  icon.src = document.querySelector("link[rel=icon]").href
  await icon.decode()

  const canvas = document.createElement("canvas")
  canvas.width = screen.width * devicePixelRatio
  canvas.height = screen.height * devicePixelRatio
  const side = canvas.width / 3
  const [left, top] = [(canvas.width - side) / 2, (canvas.height - side) / 2]

  const pen = canvas.getContext("2d")
  // The icon opens the remote, also when the page of a device made this picture.
  pen.fillStyle = getComputedStyle(document.body).getPropertyValue("--color-ink")
  pen.fillRect(0, 0, canvas.width, canvas.height)
  pen.roundRect(left, top, side, side, side / 4.5)
  pen.clip()
  pen.drawImage(icon, left, top, side, side)

  const link = document.createElement("link")
  link.rel = "apple-touch-startup-image"
  link.href = canvas.toDataURL()
  document.head.append(link)
}
