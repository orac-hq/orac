// Each page of Orac stands in a window of its own, in the size of a real screen. So the style sheet of the app sees the screen that
// it is made for. The handheld is known by the size of its whole screen, and here that is the size of its window.
const look = document
  .getElementById("look")
  .textContent.replaceAll("device-width", "width")
  .replaceAll("device-height", "height");

// Nobody can push a part on this page, so the keyboard does not stop there.
for (const part of document.querySelectorAll(".ds-row > figure > *, .ds-question > *")) part.inert = !part.matches("figcaption");

// A window gets smaller until it fits into its place.
const fit = new ResizeObserver((places) => {
  for (const { target, contentRect } of places) {
    const screen = target.firstElementChild;
    screen.style.scale = contentRect.width / screen.offsetWidth;
  }
});

const screens = [...document.querySelectorAll("iframe[data-page]")];

const drawn = screens.map((screen) => {
  const page = document.getElementById(`ds-${screen.dataset.page}`);
  const loaded = new Promise((done) => screen.addEventListener("load", done, { once: true }));
  screen.srcdoc =
    `<!doctype html><html lang="en"><meta charset="utf-8"><style>${look}</style>` +
    `<body class="${page.dataset.body}">${page.innerHTML}`;
  fit.observe(screen.parentElement);
  return loaded;
});

// The sizes come from the parts of these pages, as the browser has drawn them.
const page = (name, on) =>
  screens.find(({ dataset }) => dataset.page === name && dataset.on === on).contentDocument;
const rem = (document) => parseFloat(getComputedStyle(document.documentElement).fontSize);
const short = (number) => String(Math.round(number * 1000) / 1000);

const says = {
  type: ({ style, one }) => [style.fontSize, style.lineHeight].map((size) => short(parseFloat(size) / one)).join(" / "),
  size: ({ part, style, one }) =>
    [part.offsetHeight, parseFloat(style.borderTopLeftRadius)].map((size) => short(size / one)).join(", "),
};

Promise.all(drawn).then(() => {
  for (const { contentDocument: there } of screens) {
    // The newest line of a chat is in sight.
    there.querySelector(".lines")?.scrollTo(0, 9999);
    // The list of the rooms begins below the name (assets/js/room_list.js).
    const name = there.querySelector("[data-list=open]");
    if (name) there.documentElement.style.setProperty("--name-ends", `${name.getBoundingClientRect().bottom}px`);
  }

  for (const place of document.querySelectorAll("[data-rem]"))
    place.textContent = short(rem(page("rooms", place.dataset.rem)));

  for (const row of document.querySelectorAll("tr[data-part]")) {
    for (const cell of row.querySelectorAll("[data-on]")) {
      const there = page(row.dataset.page, cell.dataset.on);
      const part = there.querySelector(row.dataset.part);
      const style = getComputedStyle(part);
      cell.textContent = says[row.dataset.shows]({ part, style, one: rem(there) });

      if (cell.dataset.on === "phone" && row.dataset.shows === "type")
        row.querySelector("[data-example]").style.font = style.font;
    }
  }
});
