// Only the style sheet knows the screen of a handheld with buttons (assets/css/app.css).
export const hasButtons = () => getComputedStyle(document.documentElement).getPropertyValue("--has-buttons") !== ""
