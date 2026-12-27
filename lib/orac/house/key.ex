defmodule Orac.House.Key do
  @moduledoc """
  The keys that Orac knows, and the words for them.

  What a device calls a key is in the file of its type, eg `priv/types/samsung-tv.device`. A file can also have a key that
  is not in this list. The word of that key is then its name.

  Some keys change the set-up of a device, eg `Factory`, `ServiceMenu`, `Pair` and `Reboot`. A hub lists them too. They are
  not here and in none of Orac's own types, so nobody sends one by mistake. Keep it that way.

  `:play_pause` is one key for both. No hub has a command for it, and neither has a Samsung TV. The core
  takes turns there: it sends Pause first, then Play. An activity that starts begins with Pause again,
  and so does a television with no hub after it was off.
  """

  # The keys of a classic remote, with the words for them.
  @remote [
    up: "Up",
    down: "Down",
    left: "Left",
    right: "Right",
    ok: "OK",
    back: "Back",
    home: "Home",
    menu: "Menu",
    guide: "Guide",
    info: "Info",
    exit: "Exit",
    list: "List",
    volume_up: "Volume up",
    volume_down: "Volume down",
    mute: "Mute",
    channel_up: "Channel up",
    channel_down: "Channel down",
    play: "Play",
    pause: "Pause",
    play_pause: "Play or pause",
    stop: "Stop",
    rewind: "Rewind",
    fast_forward: "Fast forward",
    record: "Record",
    red: "Red",
    green: "Green",
    yellow: "Yellow",
    blue: "Blue",
    digit_0: "0",
    digit_1: "1",
    digit_2: "2",
    digit_3: "3",
    digit_4: "4",
    digit_5: "5",
    digit_6: "6",
    digit_7: "7",
    digit_8: "8",
    digit_9: "9"
  ]

  # The keys that only a device has: its power, its inputs, and a few more.
  @device [
    power: "Power",
    power_on: "On",
    power_off: "Off",
    sleep: "Sleep",
    input: "Input",
    input_tv: "TV",
    input_hdmi: "HDMI",
    input_hdmi_1: "HDMI 1",
    input_hdmi_2: "HDMI 2",
    input_hdmi_3: "HDMI 3",
    input_hdmi_4: "HDMI 4",
    input_av_1: "AV 1",
    input_av_2: "AV 2",
    input_component_1: "Component",
    skip_back: "Skip back",
    skip_forward: "Skip forward",
    last_channel: "Last channel",
    subtitles: "Subtitles"
  ]

  # The keys of the blocks that `Orac.House.Panel` has beside the remote, eg for a light. They come last, because some words
  # here are also words of a remote, and in a file the first key with that word counts.
  @blocks [
    brightness_up: "Brighter",
    brightness_down: "Darker",
    speed_up: "Faster",
    speed_down: "Slower",
    temperature_up: "Warmer",
    temperature_down: "Cooler",
    position_up: "Up",
    position_stop: "Stop",
    position_down: "Down",
    colour_warm: "Warm",
    colour_white: "White",
    colour_cold: "Cold",
    colour_red: "Red",
    colour_orange: "Orange",
    colour_yellow: "Yellow",
    colour_green: "Green",
    colour_blue: "Blue",
    colour_purple: "Purple"
  ]

  @keys @remote ++ @device ++ @blocks

  @repeating ~w(up down left right volume_up volume_down channel_up channel_down brightness_up brightness_down)a
  @power [:power, :power_on, :power_off]
  @level [:brightness_up, :brightness_down]
  @sound [:volume_up, :volume_down, :mute]
  @inputs ~w(input input_tv input_hdmi input_hdmi_1 input_hdmi_2 input_hdmi_3 input_hdmi_4 input_av_1 input_av_2
             input_component_1)a
  @playing ~w(play pause play_pause stop skip_back skip_forward)a
  @turns_off [:power, :power_off, :sleep]
  @numbers ~w(digit_0 digit_1 digit_2 digit_3 digit_4 digit_5 digit_6 digit_7 digit_8 digit_9)a

  # A light that is off goes on with a key for brighter or for a colour too. The ones in `@also_on` can start something while the thing is
  # on: a part of it can be off, and what gets warmer or moves does so with each press.
  @starts [:power, :power_on | Keyword.keys(@blocks)] --
            ~w(brightness_down speed_down temperature_down position_stop)a
  @also_on ~w(power_on temperature_up position_up position_down)a

  @type t :: atom()

  @doc "Every key, in the order that a screen can list them."
  @spec all() :: [t()]
  def all, do: Keyword.keys(@keys)

  @doc "The keys of a classic remote. An activity has some of these, and another key only where its panel names it."
  @spec remote() :: [t()]
  def remote, do: Keyword.keys(@remote)

  @doc "The keys for on and off, also the one key for both."
  @spec power() :: [t()]
  def power, do: @power

  @doc "The keys for the level of a light."
  @spec level() :: [t()]
  def level, do: @level

  @doc "The keys for the sound."
  @spec sound() :: [t()]
  def sound, do: @sound

  @doc "The keys that choose what a television shows, eg `HDMI 1`."
  @spec inputs() :: [t()]
  def inputs, do: @inputs

  @doc "The keys for what plays that Home Assistant has an action for, as `Orac.House.PlayKeys` says."
  @spec playing() :: [t()]
  def playing, do: @playing

  @doc "The keys for the numbers. A person can type a PIN with them."
  @spec numbers() :: [t()]
  def numbers, do: @numbers

  @doc "Whether a press of this key can turn its device off. One key for on and off counts too."
  @spec turns_off?(t()) :: boolean()
  def turns_off?(key), do: key in @turns_off

  @doc """
  How a press of this key turns a device, or what runs in a room: `:on` or `:off`. It is `:either` for the one key for on and off
  while nobody knows what it does, and `nil` for a key that does something else.
  """
  @spec way(t() | String.t(), Orac.House.Device.t() | Orac.House.Remote.t() | nil) ::
          :on | :off | :either | nil
  def way(:power_on, _thing), do: :on
  def way(:power, %{turns: way}) when way != nil, do: way
  def way(:power, _nobody_knows), do: :either
  def way(key, _thing), do: if(turns_off?(key), do: :off)

  @doc """
  Whether something can go on, get warmer or move with a press of this key. `state` is the one of its device. A key that only a file has
  can do anything, so it counts. Any other key can still wake a player, and `starts` in `Orac.House.Device` says that.
  """
  @spec starts?(t() | String.t(), state :: atom()) :: boolean()
  def starts?("" <> _name, _state), do: true
  def starts?(key, :on), do: key in @also_on
  def starts?(key, _off_or_not_known), do: key in @starts

  @doc "The words for a key, eg `\"HDMI 1\"`, for a screen that has no picture for it."
  @spec label(t()) :: String.t()
  def label(key), do: Keyword.fetch!(@keys, key)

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

  @doc """
  A key as the log has it, eg `":volume_up"`. The log does not say which number it was, because a person can type a PIN.

  A page of a browser can send any text as the name of a key. It stays on its line of the log.
  """
  @spec for_log(t() | String.t()) :: String.t()
  for key <- @numbers do
    def for_log(unquote(key)), do: "a number"
    def for_log(unquote(Atom.to_string(key))), do: "a number"
  end

  def for_log(key), do: inspect(key)
end
