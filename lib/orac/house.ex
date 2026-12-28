defmodule Orac.House do
  @moduledoc """
  The contract between the core of the app and its screens.

  A screen reads the rooms and tells the core what a person did. For a tile, a key or a text in a room it calls only this module, and
  `Orac.House.Key` has the names and the words of the keys. For all else there is another module, eg `Orac.Chat` for the talk with
  Claude and `Orac.Editor` for the files of the house.

  ## Read

  `rooms/0` gives the rooms as they are now, each a `Orac.House.Room`. After `subscribe/0`, the
  calling process gets `{:rooms, rooms}` with every room each time one of them changes. Every
  screen gets the same message, so all the open pages stay in step.

  One word of a person can change a hundred things, eg `Good Night`. For all changes that Home Assistant says at the same moment, a
  screen gets one message. A message about a key or a push, eg `{:tapped, ref, :taken}`, comes after the rooms with what it has changed.

  The rooms come from the files of the house, and a person can change a file while the app runs. So a room, a tile or a
  device can come and go, also while a screen shows it. Its id is the path of its file, eg `"home/kitchen/samsung-tv"`. A
  call with an id that is gone gives `{:error, :unknown_room}`, `{:error, :unknown_tile}` or `{:error, :unknown_device}`.

  `name/0` gives the name of the house itself.

  ## A camera

  Everybody at home can open a page, and ask Claude or Siri. The picture of a camera is only for a person whose phone the house trusts
  (`Orac.Phones`), and only Orac's app can show it. So `rooms/0` and `subscribe/0` have no camera, and Claude and Siri do not know that
  there is one.

  Two more calls are for the pages alone. `rooms_with_cameras/0` gives the same rooms with their cameras, each a `Orac.House.Device`
  whose `push` is `:looks`. After `subscribe_with_cameras/0`, the calling process gets `{:rooms, rooms}` with these rooms each time one
  of them changes. In a browser, a page shows only the name of a camera (`OracWeb.AppCameras.rooms/2`). A camera has no key, and
  `push/2` gives `{:error, :unknown_tile}` for its tile. `Orac.Cameras` has its picture.

  ## Push a tile

  `push/2` does the one thing that a tile does. The screen does not know what that is. The tile then
  shows `:changing` until the house answers.

  A hub starts one activity at a time. While it does, a push on another one waits for the end of that
  start, and takes the place of one that waits already. So a room ends in what a person pushed last.

  A hub can say half a minute late that an activity runs. Home Assistant is done with the start long before that. So 2
  seconds after Home Assistant is done, the tile shows `:on`, and the keys of that hub are in `keys`. A push on another
  activity goes on to wait until the hub has said it. After a push in a room that was off for a long time, the tile
  waits for the sign of the television too, if the file of this television says that it can sleep through its key for
  on.

  An activity that already runs stays as it is. But the television can be off, because a person used
  another remote, and no hub sees that. So such a push turns the television of that activity on. In the
  same way, a push on the tile for off turns the television off in a room that is off already.

  In some rooms, the speaker shows that the television came on. The file of that television says so. There, the
  core can see a television that missed the keys of the hub and stayed off after a push. It sends that one its
  key for on 1 second after the hub is done, and once more 6 seconds later, as long as it stays off. Its file can have `wakes by` too.
  Then the key of that line goes out 12 seconds later, as the last way. It does so only in a room that the core saw off for at
  least 10 minutes before the push, and when nobody has used the room meanwhile. When it comes on by that, the key for the
  input of the activity follows 6 seconds later. In that time the tile shows `:on`, as the hub says. A push on another tile
  ends this, and so does a key for that television, or a break in the link to Home Assistant. A push on the same tile sends
  both keys at once.

  That speaker still shows the television in the first minutes after that one went off. After a push in that time,
  one key for on goes out, and nothing more.

  When the television went off by itself, a hub's own "off" can turn it on. So some seconds after the hub
  is done with a push on the tile for off, the core sends the television its key for off once more. A new
  push, or a key for a device of that hub, takes this back.

  In some activities, a hub's own "off" leaves the television on, unless a key goes out before it. The file
  of such an activity names that key. There, a push on the tile for off sends that key at once, and the hub's "off"
  follows 2.5 seconds later. The tile shows `:changing` from the push on, and the keys of that hub are out of
  `keys`. In that time, another push on it changes nothing, and a push on an activity takes the "off" back.

  ## A light, a plug and a group

  A light, a plug and a group of them are devices that go on and off. So the tile of such a device does something itself,
  and `push/2` takes the id of the device too. Its `push` says what a push does:

  - `:acts`: it turns off what is on, and else it turns the thing on. The tile shows `:changing` until Home Assistant says
    that the thing is so. Another push in that time sends the same once more. The tile shows `:failed` when Home
    Assistant refuses the push, or says nothing for 10 seconds.
  - `:asks`: it does the same, but a person has to say yes first, as below.
  - `:opens`: the screen opens the panel of the device, where On and Off are keys, and `push/2` gives
    `{:error, :unknown_tile}`. Such a thing cannot say whether it is on, and its `state` is `nil`. Or it is a group that is
    off, in which each thing asks before its On.
  - `:names`: it is a switch, and its file does not say what it switches. That can be a gate, so nothing turns it on or
    off. Each push and each key gives `{:error, :not_named}`, and it is in no group. A person says what it is, with
    `Orac.SetUp.say_what/4`.

  A wall switch and other apps change these things too, and every screen hears of it as of a push.

  A group is on while anything in it is on. A push then turns all of it off, and else all of it on. It leaves a thing alone
  that does not answer, and one that asks before its Off, eg a freezer. One that asks before its On, eg a fan heater, goes
  off with the group and never comes on with it. All lights of a room are a group, and nobody has to write a file for it.

  Each of these things says for itself whether it answers, as its `state`. So it works also while `answering?` of its room
  is `false`, eg because the hub is away.

  They have keys too, and `press/2` and `tap/2` work as below:

  - `:brightness_up` and `:brightness_down` go 10 points up or down, between 1 and 100, and again every 0.4 seconds while a
    person holds the key. In a group, each light that is on goes from its own level. No press turns a light off. When all
    are off, `:brightness_up` turns on those that have a level, at 1, and `:brightness_down` is not in `keys`.
  - A colour turns a light on that is off. In a group, it goes to the lights that are on and have it. When none of them is
    on, it goes to all that have it.
  - Each light and each plug gets one action at a time. What a person asks meanwhile waits, and it becomes one action. So a
    slow light ends where the finger stopped.

  A plug that Home Assistant calls an outlet works before its file says what is in it. Its Off asks first, because that can
  be a freezer. When a file says `type: switch`, a push on the thing
  does what the switch does, also for a gate. Nothing ever goes to what Home Assistant itself has as a lock, a door, a
  garage, a gate, a valve, an alarm or a camera, whatever a file says. `Orac.HomeAssistant.Allowed` has the whole list.

  ## Ask a person first

  The file of a thing can say that a key asks first, eg `ask: Off` for a freezer. Then `push/2`, `press/2` and `tap/2` give
  `{:error, :asks}`, and nothing goes out. The screen shows the question. After a yes, and only then, it calls
  `confirm_push/2` or `confirm_tap/2` with the same ids. After a no it calls nothing.

  - A screen can see it before that. The `push` of the device is `:asks`, the tile of an activity has `asks?`, and `asks`
    of a device or of a remote has the keys.
  - Nobody is asked about a push that sends nothing, eg the Off of what is off already, or about the same push once more.
  - A group has an `ask` of its own. It does nothing with a thing in it that would need a yes for that.
  - Claude asks for more, eg before a TV goes off. `off_keys` and `claude_asks?` have that, and no page needs it.

  ## A thing that goes off by itself

  The file of a light, a plug or a group can say how long it may stay on, with `off after`. The core turns it off when that
  time is over, whoever turned it on, also after a new start of Orac. `off_at` of the device says when that is, by the clock
  of the house. For a group, it is the time of the last thing in it.

  - The time counts from the moment at which Home Assistant heard that the thing is on. Only an "off" of the thing ends it. A
    new start of Home Assistant or of Orac gives no more time, and neither does a thing that was away for a while.
  - With no link to Home Assistant, or while the thing does not answer, it goes off as soon as that is over.
  - One "off" goes out. When the thing does not take it, its tile shows `:failed`, as after a push, and `off_at` is `nil`. The
    core tries it again only after the thing, Home Assistant or Orac itself was away. So this protects nobody from a heater.

  ## Press a key

  `press/2` says that a key went down, and `release/2` that a person let it go. The core sends the
  key at once. While a person holds an arrow, a volume key or a channel key, the core repeats it.

  A release can get stuck on its way, eg when the Wi-Fi of a screen stops for a moment. So a key repeats only
  while the screen goes on to say that it is down, with `still_down/2`:

  - Say it 0.3 seconds after the press, and then every 0.3 seconds until the release. Only the keys of
    `Orac.House.Key.repeats?/1` need it. The first repeat is due 0.4 seconds after the press, and the
    fastest keys then repeat every 0.15 seconds.
  - Each word allows two repeats. Many words at once allow two as well.
  - With no word, the key waits. The next word lets it go on, and the first repeat follows some time after that
    word, so that a release right behind it comes first.

  A key belongs to what runs in a room, or to one device:

  - with the id of a room, eg `press("home/kitchen", :up)`, the key does what it does in the activity
    that runs there. The core knows which device takes it;
  - with the ids of a room and of a device, eg `press({"home/kitchen", "home/kitchen/samsung-tv"}, :power_off)`, it
    goes to that device alone. It works while nothing runs, and it leaves what runs as it is. The volume
    and the mute are different: they go to what plays the sound of that device, eg the speaker of the room.

  For both:

  - A key is in the `keys` of a room or a device when a press of it is accepted now, and only then. There are two exceptions: On for
    a TV or a player that is on already, and Off for one that is off. They are not in `keys`, and a press of them gives `:ok` and
    sends nothing.
  - While a hub starts an activity or turns its room off, Home Assistant keeps every key for that hub,
    and at the end it sends them all at once. So in that time those keys are out of `keys`, and a
    press gives `{:error, :changing}`. The volume and the mute still work when what plays the sound has a way of its own, eg a speaker
    in Home Assistant.
  - One hold of `:volume_up` makes the sound louder by 20 points at most. To go on, a person lets go
    and presses again. The other keys have no such limit.
  - A speaker that starts to play its television goes to 0 by itself, and about 3 seconds later it is back at
    its level. In that time the `volume` of the room keeps the level from before the start, and a volume key
    counts from it. So `:volume_up` at 30 asks for 32, also while the speaker says 0.
  - A press of a key that is already down does nothing. So the key repeat of a browser is harmless.
  - Send one release for each press, also when a finger slides off the key.
  - The core lets a key go by itself when the process that pressed it ends. A key that is down
    repeats no more when it stops working, when a device does not take it, and after 4 seconds. An arrow has 10 seconds.

  ## Tap a key

  `tap/2` is for a caller that presses a key for a moment and wants to know what became of it, eg the chat. It is a
  press and its release in one. The key goes out once, and nobody has to let it go. It gives `{:ok, ref}`, and then
  the calling process gets one message:

  - `{:tapped, ref, :taken}`: Home Assistant sent the key, and the device has no error. For a device behind a
    Harmony Hub it only says that the hub has it.
  - `{:tapped, ref, {:not_taken, device}}`: the device did not take it, or nobody can say that it did, eg because the
    link to Home Assistant ended. `device` is its name, or `nil` when its file has gone in the meantime. When its file says
    `show: no`, or that of its room, it is `{:hidden, name}`. A person can hear that name, and Claude never gets it.

  ## Send a text

  `send_text/2` types a text for a person, eg into the search of an app. It goes to what runs in the room. A room says
  in `remote.text` whether that takes a text, as `Orac.House.Remote` says. It gives `:ok` when the text is on its
  way. It goes out once. Then the calling process gets one message:

  - `{:text, room_id, :ok}`: the device took it, with no error. The app on the television can still ignore it, and
    nobody says so.
  - `{:text, room_id, :failed}`: the device did not take it, or nobody can say that it did.

  A text can be a password. So it goes into no log, and no other screen hears of it.

  - `longest_text/0` is how many characters a text can have. A line break becomes a space.
  - An Apple TV takes a text only while an app there has a text field open. Else `send_text/2` gives
    `{:error, :closed}`. A new text takes the place of the one in the field.
  - A Roku gets one letter at a time, about 0.1 seconds for each, so the message can come some seconds later. A Roku
    does not say whether an app has a text field open.
  - A Roku adds each text to the one in the field. So the core first takes the last text away, one key for each letter
    that it sent itself. One key too many can leave the search. So it does that only when all of this is true: the Roku
    took that text, at most 2 minutes ago; the text had nothing but plain letters, digits and single spaces; the same
    app is still in front; and no key and no push went to that Roku since. Else the new text comes after the old one.
    The core does not see what a person does with the Roku's own remote.
  - A text goes out in its place among the keys for that device. A key waits behind it for 1 second, as behind another
    key, and so does a text.

  ## When a device does not take it

  `press/2` and `push/2` give `:ok` as soon as the core has the key or the push. The device can still miss it.
  Then the process that called gets `{:not_taken, target, key, device}`:

  - `target` and `key` are the ones of the press. `device` is the name of the device that did not take the
    key, eg `"Roku"`. It is not always the one of the page: the volume of an Apple TV can go to the television. It is
    `nil` when its file has gone in the meantime.
  - One press brings one such message at most, also when the key repeats.
  - `keys` stays as it is, because the next press can work.
  - The tile of a push shows `:failed`, and no message comes. But a push on what runs already leaves its tile
    as it is, so that one brings `{:push_not_taken, room_id, tile_id, device}`. There, `device` is `nil` when no
    device of the room took the push, eg because it went to the hub.

  The message comes when Home Assistant refuses the key. A device with a remote of its own in Home Assistant, eg a Roku or an Apple TV,
  can also hang. Then each key ends after 5 seconds, and nobody can take one back. So such a device gets one key at a time, unless its
  type has `keys at once: yes`:

  - The next press waits until the device is done with the one before. After 1 second it is dropped, and the
    message comes. So no key goes out more than 1 second after its press.
  - The message also comes when a key that went out has no answer after 2.5 seconds. The device can still take
    that one later.

  ## A room with no hub

  Some rooms have no Harmony Hub. The app makes their activities itself, eg `Watch Roku`. A screen
  treats them like the others. This is what differs:

  - A room is there before somebody sets up its devices. It then has no tiles, no devices, no remote
    and no volume. When a part of its devices is there, it has what those can do.
  - The television plays the sound of the room, unless its file names a speaker. When Home Assistant does not have it, the
    volume keys go to the Apple TV, and that one passes them on over HDMI. There is no mute then, and `volume` is `nil`.
    Some Apple TVs do not pass them on, and then their file says so. There, no volume key is in `keys` or `has`.
    The app does not see such a television, so an activity is on while its player is awake.
  - The app can also have a television for its sound alone, eg an old Samsung TV. It is a device with
    `:volume_up`, `:volume_down` and `:mute`, and the other devices of the room have those three from it. They
    are in `keys` while that television is on. It never reports a level, so `volume` is `nil`, also while it is
    mute. The tiles do not depend on it: the activity is on while its player is awake.
  - An Apple TV can sleep on after a push, eg in the first seconds after its "off", and it does not say so. So
    the core wakes it again 6 seconds later, three times at most, and the tile shows `:changing` until then.
    When it does not wake up, the tile shows `:failed`, about 28 seconds after the push. A push on the tile for
    off ends this, and so does a press of `:power_off` in that room.
  - The Apple TV can still wake after that, by a wake that is on its way. So the tile for off shows `:changing` for
    6 seconds. When the Apple TV wakes in that time, the core sends it to sleep once more, 6 seconds later, and
    the tile shows `:changing` until then. Any other push or key in that room takes this back. A press of
    `:power_off` does what the tile does here.
  - The key `:power_on` of an Apple TV does what its tile does. It works also while Home Assistant is not
    connected to that Apple TV, and then none of its other keys does.
  - Another television says it last that it is on, up to 50 seconds after the push. A push on an activity
    that is still on its way goes out again, so a person does not have to wait that long.
  - Each key goes straight to its device. So the keys also work while an activity starts, except for
    those of a television that is off.
  """

  alias Orac.House.{Key, Room, Server, TypedText}

  @typedoc "What a key belongs to: what runs in a room, or one device of a room."
  @type target :: String.t() | {room_id :: String.t(), device_id :: String.t()}

  @typedoc "A key that Orac knows, or the word of one that only the files of the house have, eg `\"Netflix\"`."
  @type key :: Key.t() | String.t()

  @typedoc """
  Why nothing goes out. With `:asks`, a person has to say yes first. Then `confirm_push/2` or `confirm_tap/2` does it. With
  `:no_such_key`, the thing does not have the key, or a player does not take it now, eg a Pause while nothing plays. With
  `:not_named`, nobody has said yet what the switch is.
  """
  @type refusal ::
          :asks
          | :unknown_room
          | :unknown_tile
          | :unknown_device
          | :no_answer
          | :changing
          | :nothing_runs
          | :no_such_key
          | :not_named

  @doc """
  The name of the house, eg `"Home"`. A line in its files gives it, or else the name of their folder. No message comes when
  it changes.
  """
  @spec name(GenServer.server()) :: String.t()
  def name(server \\ Server), do: Orac.call(server, :name)

  @doc "The rooms as they are now, in the order of the files. The ones with nothing in them come last. No camera is in them."
  @spec rooms(GenServer.server()) :: [Room.t()]
  def rooms(server \\ Server), do: Orac.call(server, :rooms)

  @doc "The rooms as they are now, with their cameras. Only a page of the house asks for these."
  @spec rooms_with_cameras(GenServer.server()) :: [Room.t()]
  def rooms_with_cameras(server \\ Server), do: Orac.call(server, :rooms_with_cameras)

  @doc """
  The country, the time zone and the language of the house, as Home Assistant has them. They are `nil` until it has said them.
  """
  @spec region(GenServer.server()) :: Orac.HomeAssistant.region()
  def region(server \\ Server), do: Orac.call(server, :region)

  @doc "Whether the house has something on which a person can type a text (`send_text/3`), eg an Apple TV or a Roku."
  @spec takes_texts?(GenServer.server()) :: boolean()
  def takes_texts?(server \\ Server), do: Orac.call(server, :takes_texts?)

  @doc "Sends the calling process `{:rooms, rooms}` each time a room changes."
  @spec subscribe(GenServer.name()) :: :ok | {:error, term()}
  def subscribe(server \\ Server),
    do: Phoenix.PubSub.subscribe(Orac.PubSub, Server.topic(server))

  @doc "Does the same as `subscribe/1`, for the rooms with their cameras."
  @spec subscribe_with_cameras(GenServer.name()) :: :ok | {:error, term()}
  def subscribe_with_cameras(server \\ Server),
    do: Phoenix.PubSub.subscribe(Orac.PubSub, Server.topic_with_cameras(server))

  @doc "Does what the tile does. The tile can be the one of a device, eg of a light."
  @spec push(String.t(), String.t(), GenServer.server()) :: :ok | {:error, refusal()}
  def push(room_id, tile_id, server \\ Server),
    do: Orac.call(server, {:push, room_id, tile_id, false})

  @doc "Does what the tile does, after a person said yes to the question about it."
  @spec confirm_push(String.t(), String.t(), GenServer.server()) :: :ok | {:error, refusal()}
  def confirm_push(room_id, tile_id, server \\ Server),
    do: Orac.call(server, {:push, room_id, tile_id, true})

  @doc "The key went down."
  @spec press(target(), key(), GenServer.server()) :: :ok | {:error, refusal()}
  def press(target, key, server \\ Server), do: Orac.call(server, {:press, target, key})

  @doc "Presses the key for a moment. The caller then gets one message, `{:tapped, ref, result}`."
  @spec tap(target(), key(), GenServer.server()) :: {:ok, reference()} | {:error, refusal()}
  def tap(target, key, server \\ Server), do: Orac.call(server, {:tap, target, key, false})

  @doc "Presses the key as `tap/2` does, after a person said yes to the question about it."
  @spec confirm_tap(target(), key(), GenServer.server()) ::
          {:ok, reference()} | {:error, refusal()}
  def confirm_tap(target, key, server \\ Server),
    do: Orac.call(server, {:tap, target, key, true})

  @doc "Types the text for a person. The caller then gets one message, `{:text, room_id, :ok | :failed}`."
  @spec send_text(String.t(), String.t(), GenServer.server()) ::
          :ok | {:error, refusal() | :closed | :empty | :too_long}
  def send_text(room_id, text, server \\ Server) do
    with {:ok, text} <- TypedText.new(text),
         do: Orac.call(server, {:send_text, room_id, text})
  end

  @doc "How many characters a text can have."
  @spec longest_text() :: pos_integer()
  defdelegate longest_text, to: TypedText, as: :longest

  @doc "The key is still down. It does nothing for a key that is not, eg when the word comes too late."
  @spec still_down(target(), key(), GenServer.server()) :: :ok
  def still_down(target, key, server \\ Server),
    do: Orac.call(server, {:still_down, target, key})

  @doc "A person let the key go. A key that is not down stays as it is."
  @spec release(target(), key(), GenServer.server()) :: :ok
  def release(target, key, server \\ Server), do: Orac.call(server, {:release, target, key})
end
