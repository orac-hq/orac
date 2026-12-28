import "./by_hand"
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {Lines, ownChat, Words} from "./chat"
import "./copy"
import "./edges"
import Field from "./field"
import FileText from "./file_text"
import "./full_load"
import Hands from "./hands"
import {KeptRooms, keptRooms} from "./kept_rooms"
import {LastRoom, ownRoom} from "./last_room"
import Link, {gap, pause} from "./link"
import {inApp, tell} from "./native_app"
import NewRoom from "./new_room"
import RoomList from "./room_list"
import RoomOrder from "./room_order"
import {drawStart} from "./start_picture"
import Type from "./type"

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const live = document.querySelector("meta[name='live']").getAttribute("content")

// It has no fallback to long polling. At home nothing stops a websocket, and a remote must be quick.
const liveSocket = new LiveSocket(live, Socket, {
  transport: Link,
  // A link can die and still look open. Until the page knows that, each push is lost without a word. So it
  // asks the app for a sign of life every two seconds, and waits two seconds for it. With Phoenix's own 30,
  // the page took up to a minute to say that it had lost the app (OracWeb.Screens.lost).
  heartbeatIntervalMs: 2_000,
  reconnectAfterMs: pause,
  // When a push got lost with the link, LiveView loads the page that the person asked for (full_load.js). Before that, it waits
  // 5 to 10 seconds, so that a thousand pages do not all come at once. A house has a few pages, and here a person waits. Only a
  // page that has loaded ten times and never got its link waits, so that Orac gets time for whatever it is.
  reloadJitterMin: 1,
  reloadJitterMax: 1,
  failsafeJitter: 5_000,
  params: () => ({
    _csrf_token: csrfToken,
    last_room: ownRoom(),
    ...keptRooms(),
    chat: ownChat(),
    ...gap(),
  }),
  hooks: {Field, FileText, Hands, KeptRooms, LastRoom, Lines, NewRoom, RoomList, RoomOrder, Type, Words},
})

liveSocket.connect()
tell("ready")

// Only the browser of an iPhone or an iPad says false here, and the native app. A page that is open from the Home Screen
// says true.
if (navigator.standalone === false && !inApp) drawStart()

// For the console of the browser, eg liveSocket.enableDebug().
window.liveSocket = liveSocket
