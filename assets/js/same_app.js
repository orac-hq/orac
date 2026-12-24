// Loads the page again when the app has started again since it drew this page.
//
// The app can then be a later one, whose pages need another script and another look. An open page would
// keep the old ones, and on the Home Screen of a phone it has no button to load it again.
export default {
  mounted() {
    this.app = this.el.dataset.app
  },

  updated() {
    if (this.el.dataset.app !== this.app) window.location.reload()
  },
}
