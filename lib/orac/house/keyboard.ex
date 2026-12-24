defmodule Orac.House.Keyboard do
  @moduledoc """
  How a typed text goes to what runs in a room, from the source of Home Assistant 2026.12.3 and of the libraries
  that it uses. A real Roku and a real Apple TV took texts this way too.

  - **An Apple TV** takes a text while an app has a text field open. It has a sensor in Home Assistant that says so,
    and the name of that one begins with the name of its remote. A text takes the place of the one that is in the
    field. When the field closes at that moment, the text goes nowhere, and no error comes.
  - **A Roku** gets a text one letter at a time, as if a person pressed a key for each. It does not say whether an app
    has a text field open. A text comes after the one that is in the field. So a new one takes the place of the last one
    only when some keys take the letters away first, one key for each. That is not tried on a real one yet. One key
    too many can perhaps leave the search, because some platforms have one code for that key and for Back.

  A Harmony Hub sends no text. So a device behind a hub takes one only by a remote of its own in Home Assistant.

  An app on the television can draw letters of its own and ignore the text. No error comes then either.
  """

  alias Orac.{HomeAssistant, House.Appliance, House.TypedText}

  @enforce_keys [:device, :remote, :takes_text]
  defstruct [:device, :remote, :takes_text, :sensor]

  @typedoc """
  The way to one device. `device` is its name. `takes_text` is what has to be so before a text can go out. `sensor`
  says whether a text field is open, and it is `nil` for a device that does not say it.
  """
  @type t :: %__MODULE__{
          device: String.t(),
          remote: String.t(),
          takes_text: Appliance.condition(),
          sensor: String.t() | nil
        }

  @doc "The way to a player in a room with no hub."
  @spec new(Appliance.t()) :: t()
  def new(%{kind: :apple_tv, name: name, remote: remote}), do: apple_tv(name, remote)

  def new(%{kind: :roku, name: name, remote: remote} = roku),
    do: %__MODULE__{device: name, remote: remote, takes_text: Appliance.takes_keys(roku)}

  @doc "The way to an Apple TV, by its remote in Home Assistant."
  @spec apple_tv(device :: String.t(), remote :: String.t()) :: t()
  def apple_tv(name, "remote." <> id = remote) do
    sensor = "binary_sensor.#{id}_keyboard_focus"
    %__MODULE__{device: name, remote: remote, takes_text: {sensor, ["on"]}, sensor: sensor}
  end

  @doc "The action that types a text."
  @spec type(t(), TypedText.t()) :: HomeAssistant.action()
  def type(%{sensor: nil, remote: remote}, text) do
    data = %{command: TypedText.behind(text, "Lit_"), delay_secs: 0}
    %{service: "remote.send_command", entity: remote, data: data}
  end

  def type(%{remote: remote}, text),
    do: %{service: "apple_tv.set_keyboard_text", entity: remote, data: %{text: text}}

  @doc """
  The same action, but its text takes the place of the last one on that device, which has this many letters.

  An Apple TV does that by itself, and a key has no text. So their actions stay as they are.
  """
  @spec in_place(HomeAssistant.action(), letters :: pos_integer()) :: HomeAssistant.action()
  def in_place(%{data: %{command: %TypedText{} = text}} = action, letters),
    do:
      put_in(action.data.command, TypedText.in_place(text, List.duplicate("backspace", letters)))

  def in_place(action, _letters), do: action

  @doc """
  How many letters an action adds on a Roku, or `nil` when it adds none, or when nobody can be sure.

  An app can take a sign for two letters, or leave it out. So only a text of plain words is sure: letters with no accent
  and digits, with one space between two words. A space at the end is sure too, because each space between two words is
  at the end for a moment.
  """
  @spec letters(HomeAssistant.action()) :: pos_integer() | nil
  def letters(%{data: %{command: %TypedText{text: "Lit_" <> text}}}),
    do: if(text =~ ~r/\A[a-z0-9]+( [a-z0-9]+)* ?\z/i, do: String.length(text))

  def letters(_a_key_or_a_text_for_an_apple_tv), do: nil

  @doc "Whether an action types a text."
  @spec types?(HomeAssistant.action()) :: boolean()
  def types?(%{data: data}), do: Enum.any?(data, &match?({_name, %TypedText{}}, &1))
end
