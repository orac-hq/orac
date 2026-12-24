defmodule Orac.House.Key do
  @moduledoc """
  The keys that the app can send, the words for them, and the names that the house has for them.

  A hub names each key of an activity and of a device, eg `DirectionUp` or `Select`. Some keys go by
  more than one name: an Apple TV has `Back`, and a Samsung TV has `Return`. The first name in the
  list that the hub has is the one that counts. A TV box can have no `Home`. There, `:home` and
  `:menu` both open its menu.

  A hub also lists keys that change the set-up of a device, eg `Factory`, `ServiceMenu`, `Pair` and
  `Reboot`. They are not in this list, so no screen can offer them and the app cannot send them.
  Keep it that way: a key that is new here goes to every device that has it.

  A device that has a remote of its own in Home Assistant has other names again, eg `KEY_RETURN` on a
  Samsung TV. Those lists have only keys from the list here, so the same rule holds for them.

  No hub has a key for `:input_hdmi`. A Samsung TV has one, and it has none for each socket.

  `:play_pause` is one key for both. No hub has a name for it, and neither has a Samsung TV. The core
  takes turns there: it sends Pause first, then Play. An activity that starts begins with Pause again,
  and so does a television with no hub after it was off.
  """

  # The keys of a classic remote. Each has the words for it, and the names that a hub can give it.
  @remote [
    up: {"Up", ["DirectionUp"]},
    down: {"Down", ["DirectionDown"]},
    left: {"Left", ["DirectionLeft"]},
    right: {"Right", ["DirectionRight"]},
    ok: {"OK", ["Select"]},
    back: {"Back", ["Back", "Return"]},
    home: {"Home", ["Home", "Menu"]},
    menu: {"Menu", ["Menu"]},
    guide: {"Guide", ["Guide"]},
    info: {"Info", ["Info"]},
    exit: {"Exit", ["Exit"]},
    list: {"List", ["List"]},
    volume_up: {"Volume up", ["VolumeUp"]},
    volume_down: {"Volume down", ["VolumeDown"]},
    mute: {"Mute", ["Mute"]},
    channel_up: {"Channel up", ["ChannelUp"]},
    channel_down: {"Channel down", ["ChannelDown"]},
    play: {"Play", ["Play"]},
    pause: {"Pause", ["Pause"]},
    play_pause: {"Play or pause", []},
    stop: {"Stop", ["Stop"]},
    rewind: {"Rewind", ["Rewind"]},
    fast_forward: {"Fast forward", ["FastForward"]},
    record: {"Record", ["Record"]},
    red: {"Red", ["Red"]},
    green: {"Green", ["Green"]},
    yellow: {"Yellow", ["Yellow"]},
    blue: {"Blue", ["Blue"]},
    digit_0: {"0", ["Number0"]},
    digit_1: {"1", ["Number1"]},
    digit_2: {"2", ["Number2"]},
    digit_3: {"3", ["Number3"]},
    digit_4: {"4", ["Number4"]},
    digit_5: {"5", ["Number5"]},
    digit_6: {"6", ["Number6"]},
    digit_7: {"7", ["Number7"]},
    digit_8: {"8", ["Number8"]},
    digit_9: {"9", ["Number9"]}
  ]

  # The keys that only a device has: its power, its inputs, and a few more.
  @device [
    power: {"Power", ["PowerToggle"]},
    power_on: {"On", ["PowerOn"]},
    power_off: {"Off", ["PowerOff"]},
    sleep: {"Sleep", ["Sleep"]},
    input: {"Input", ["Input", "Source"]},
    input_tv: {"TV", ["InputTv"]},
    input_hdmi: {"HDMI", []},
    input_hdmi_1: {"HDMI 1", ["InputHdmi1"]},
    input_hdmi_2: {"HDMI 2", ["InputHdmi2"]},
    input_hdmi_3: {"HDMI 3", ["InputHdmi3"]},
    input_hdmi_4: {"HDMI 4", ["InputHdmi4"]},
    input_av_1: {"AV 1", ["InputAv1"]},
    input_av_2: {"AV 2", ["InputAv2"]},
    input_component_1: {"Component", ["InputComponent1"]},
    skip_back: {"Skip back", ["SkipBackward"]},
    skip_forward: {"Skip forward", ["SkipForward"]},
    last_channel: {"Last channel", ["PrevChannel"]},
    subtitles: {"Subtitles", ["Subtitle", "AD/Subt"]}
  ]

  # The keys of the blocks that `Orac.House.Panel` has beside the remote, eg for a light. No hub has a name for one. They
  # come last, because some words here are also words of a remote, and in a file the first key with that word counts.
  @blocks [
    brightness_up: {"Brighter", []},
    brightness_down: {"Darker", []},
    speed_up: {"Faster", []},
    speed_down: {"Slower", []},
    temperature_up: {"Warmer", []},
    temperature_down: {"Cooler", []},
    position_up: {"Up", []},
    position_stop: {"Stop", []},
    position_down: {"Down", []},
    colour_warm: {"Warm", []},
    colour_white: {"White", []},
    colour_cold: {"Cold", []},
    colour_red: {"Red", []},
    colour_orange: {"Orange", []},
    colour_yellow: {"Yellow", []},
    colour_green: {"Green", []},
    colour_blue: {"Blue", []},
    colour_purple: {"Purple", []}
  ]

  @keys @remote ++ @device ++ @blocks

  # What Home Assistant's own remote for each kind of device calls the keys, from its source and its
  # pages. An Apple TV has the volume of its television, and no mute. A Roku has one key for play and
  # pause. A Samsung TV has one key for HDMI, and none for a single socket. On real devices, the names for up,
  # down and OK worked on a Roku, those for OK, home, left and right on an Apple TV, and those for the sound on an
  # old Samsung TV. The other names are not tried yet.
  #
  # An old Samsung TV takes most of the names of a new one. Its names here are from a published test on a set of
  # 2011, a D5000. That one has no Smart Hub. On a set of 2012, `KEY_CONTENTS` opened the Smart Hub, so that is its
  # Home. It has no key for its power here, because its player turns it on and off.
  @own_names %{
    apple_tv: %{
      up: "up",
      down: "down",
      left: "left",
      right: "right",
      ok: "select",
      back: "menu",
      home: "home",
      menu: "menu",
      volume_up: "volume_up",
      volume_down: "volume_down",
      play: "play",
      pause: "pause",
      play_pause: "play_pause"
    },
    roku: %{
      up: "up",
      down: "down",
      left: "left",
      right: "right",
      ok: "select",
      back: "back",
      home: "home",
      info: "info",
      play_pause: "play",
      rewind: "reverse",
      fast_forward: "forward",
      skip_back: "replay"
    },
    samsung_tv: %{
      up: "KEY_UP",
      down: "KEY_DOWN",
      left: "KEY_LEFT",
      right: "KEY_RIGHT",
      ok: "KEY_ENTER",
      back: "KEY_RETURN",
      home: "KEY_HOME",
      menu: "KEY_MENU",
      guide: "KEY_GUIDE",
      info: "KEY_INFO",
      exit: "KEY_EXIT",
      list: "KEY_CH_LIST",
      volume_up: "KEY_VOLUP",
      volume_down: "KEY_VOLDOWN",
      mute: "KEY_MUTE",
      channel_up: "KEY_CHUP",
      channel_down: "KEY_CHDOWN",
      play: "KEY_PLAY",
      pause: "KEY_PAUSE",
      stop: "KEY_STOP",
      rewind: "KEY_REWIND",
      fast_forward: "KEY_FF",
      red: "KEY_RED",
      green: "KEY_GREEN",
      yellow: "KEY_YELLOW",
      blue: "KEY_CYAN",
      digit_0: "KEY_0",
      digit_1: "KEY_1",
      digit_2: "KEY_2",
      digit_3: "KEY_3",
      digit_4: "KEY_4",
      digit_5: "KEY_5",
      digit_6: "KEY_6",
      digit_7: "KEY_7",
      digit_8: "KEY_8",
      digit_9: "KEY_9",
      input: "KEY_SOURCE",
      input_tv: "KEY_TV",
      input_hdmi: "KEY_HDMI",
      last_channel: "KEY_PRECH"
    },
    old_samsung_tv: %{
      up: "KEY_UP",
      down: "KEY_DOWN",
      left: "KEY_LEFT",
      right: "KEY_RIGHT",
      ok: "KEY_ENTER",
      back: "KEY_RETURN",
      home: "KEY_CONTENTS",
      menu: "KEY_MENU",
      exit: "KEY_EXIT",
      volume_up: "KEY_VOLUP",
      volume_down: "KEY_VOLDOWN",
      mute: "KEY_MUTE",
      input: "KEY_SOURCE"
    }
  }

  @repeating ~w(up down left right volume_up volume_down channel_up channel_down brightness_up brightness_down)a
  @sound [:volume_up, :volume_down, :mute]
  @inputs ~w(input input_tv input_hdmi input_hdmi_1 input_hdmi_2 input_hdmi_3 input_hdmi_4 input_av_1 input_av_2
             input_component_1)a
  @turns_off [:power, :power_off, :sleep]

  @type t :: atom()

  @typedoc "A kind of device that has a remote of its own in Home Assistant."
  @type kind :: :apple_tv | :roku | :samsung_tv | :old_samsung_tv

  @doc "Every key, in the order that a screen can list them."
  @spec all() :: [t()]
  def all, do: Keyword.keys(@keys)

  @doc "The keys of a classic remote. An activity has some of these, and never another key."
  @spec remote() :: [t()]
  def remote, do: Keyword.keys(@remote)

  @doc "The keys for the sound."
  @spec sound() :: [t()]
  def sound, do: @sound

  @doc "The keys that choose what a television shows, eg `HDMI 1`."
  @spec inputs() :: [t()]
  def inputs, do: @inputs

  @doc "Whether a press of this key can turn its device off. One key for on and off counts too."
  @spec turns_off?(t()) :: boolean()
  def turns_off?(key), do: key in @turns_off

  @doc "The words for a key, eg `\"HDMI 1\"`, for a screen that has no picture for it."
  @spec label(t()) :: String.t()
  def label(key), do: @keys |> Keyword.fetch!(key) |> elem(0)

  @doc "The names that a hub can give this key, the preferred name first."
  @spec hub_names(t()) :: [String.t()]
  def hub_names(key), do: @keys |> Keyword.fetch!(key) |> elem(1)

  @doc "The name of this key on Home Assistant's own remote for a kind of device, or `nil`."
  @spec own_name(kind(), t()) :: String.t() | nil
  def own_name(kind, key), do: @own_names[kind][key]

  @doc """
  Whether the key repeats while a person holds it.

  The arrows, the volume, the channels and the brightness repeat. The others act once for each press: a repeated
  mute would turn the sound off and on again.
  """
  @spec repeats?(t()) :: boolean()
  def repeats?(key), do: key in @repeating

  @doc "The key with this name, eg from the parameters of an event."
  @spec parse(String.t()) :: {:ok, t()} | {:error, :no_such_key}
  for key <- Keyword.keys(@keys) do
    def parse(unquote(Atom.to_string(key))), do: {:ok, unquote(key)}
  end

  def parse(_name), do: {:error, :no_such_key}
end
