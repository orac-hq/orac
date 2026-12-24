defmodule OracWeb.Buttons do
  @moduledoc """
  What each button does, on each screen. A handheld with buttons can open the page too, eg a Raspberry Pi in a
  PocketTerm35, and any keyboard works in the same way.

  This is the one place that says so. The page takes the names on its keys from here too, so a name
  and what its button does cannot differ.

  The small keyboard of the handheld sends the same codes as the buttons above it. So its letter A does
  what the button A does.
  """

  alias Orac.House.Key

  @typedoc """
  What a button asks for:

  - `{:key, key}`: a key of the remote or of a device, down for as long as the button is down.
  - `{:ring, direction}`: the ring moves to the next tile.
  - `:push`: the push of the tile that has the ring, or of the answer that has it.
  - `:no`: the no to a question of Claude.
  - `:type`: the field for a text on the television.
  - `{:go, page}`: another page.
  - `{:room, number}`: the remote of the room that has this number in the list.
  """
  @type action ::
          {:key, Key.t()}
          | {:ring, :up | :down | :left | :right}
          | {:go, :home | :rooms | :devices | :chat}
          | {:room, pos_integer()}
          | :push
          | :no
          | :type

  @typedoc """
  The home page is `:remote` while something runs in its room, and `:idle` while nothing does.
  `:devices` is the page of all the devices, and `:device` is the page of one. The chat is `:asking`
  while Claude waits for a yes or a no, and else `:chat`.
  """
  @type screen :: :remote | :idle | :no_answer | :rooms | :devices | :device | :chat | :asking

  # Each action has its buttons. The page shows the name of the first one.
  @to_home {{:go, :home}, ["B", "Backspace"]}
  @to_rooms {{:go, :rooms}, ["Tab"]}
  @to_devices {{:go, :devices}, ["D"]}
  @to_chat {{:go, :chat}, ["V"]}

  # In the chat, the letters and the numbers go into the words of the person. So the ways out are on
  # buttons that write nothing.
  @from_chat [{{:go, :home}, ["Start"]}, {{:go, :rooms}, ["Tab"]}, {{:go, :devices}, ["Select"]}]

  @tiles [
    {{:ring, :up}, ["Up"]},
    {{:ring, :down}, ["Down"]},
    {{:ring, :left}, ["Left"]},
    {{:ring, :right}, ["Right"]},
    {:push, ["A", "Enter"]}
  ]

  @keys [
    {{:key, :up}, ["Up"]},
    {{:key, :down}, ["Down"]},
    {{:key, :left}, ["Left"]},
    {{:key, :right}, ["Right"]},
    {{:key, :ok}, ["A", "Enter"]},
    {{:key, :back}, ["B", "Backspace"]},
    {{:key, :home}, ["X"]},
    {{:key, :menu}, ["E"]},
    {{:key, :info}, ["?"]},
    {{:key, :volume_down}, ["L"]},
    {{:key, :volume_up}, ["R"]},
    {{:key, :mute}, ["M"]},
    {{:key, :channel_down}, ["Select"]},
    {{:key, :channel_up}, ["Start"]},
    {{:key, :guide}, ["G"]},
    {{:key, :rewind}, ["<"]},
    {{:key, :play_pause}, ["Y", "Space"]},
    {{:key, :fast_forward}, [">"]},
    {{:key, :stop}, ["S"]},
    {{:key, :record}, ["C"]},
    {{:key, :list}, ["T"]},
    {{:key, :exit}, ["Q"]},
    {{:key, :red}, ["U"]},
    {{:key, :green}, ["I"]},
    {{:key, :yellow}, ["O"]},
    {{:key, :blue}, ["P"]},
    {{:key, :digit_0}, ["0"]},
    {{:key, :digit_1}, ["1"]},
    {{:key, :digit_2}, ["2"]},
    {{:key, :digit_3}, ["3"]},
    {{:key, :digit_4}, ["4"]},
    {{:key, :digit_5}, ["5"]},
    {{:key, :digit_6}, ["6"]},
    {{:key, :digit_7}, ["7"]},
    {{:key, :digit_8}, ["8"]},
    {{:key, :digit_9}, ["9"]}
  ]

  # In a list of the rooms, the number of a room opens its remote.
  @room_numbers for number <- 1..9, do: {{:room, number}, [to_string(number)]}

  @screens %{
    remote: @keys ++ [{:type, ["W"]}, @to_rooms, @to_devices, @to_chat],
    idle: @tiles ++ [@to_rooms, @to_devices, @to_chat],
    no_answer: [@to_rooms, @to_devices, @to_chat],
    rooms: @tiles ++ @room_numbers ++ [@to_home, @to_devices, @to_chat],
    devices: @tiles ++ @room_numbers ++ [@to_home, @to_rooms, @to_chat],
    device: @keys ++ [@to_rooms, @to_devices, @to_chat]
  }

  # A person can push these without a look, because the ring of a question starts on the no.
  @asking [
    {{:ring, :left}, ["Left"]},
    {{:ring, :right}, ["Right"]},
    {:push, ["A", "Enter"]},
    {:no, ["B", "Backspace"]}
  ]

  @buttons @screens |> Map.values() |> Enum.concat() |> Map.new()

  # For the keys of a device that have no button on a remote, eg the inputs of a television. There are
  # more of them than letters that are free. So the first one that a device has gets the first of
  # these, and so on.
  @spare ["W", "F", "H", "J", "K", "Z", "N", "-", "=", ";", "'"]

  # After those come the letters of the keys that the device does not have, eg "T" when it has no list.
  @letters for {{:key, key}, [<<letter>>]} <- @keys, letter in ?A..?Z, do: {key, <<letter>>}

  @doc """
  What the button with this code does on a screen, or `nil` when it does nothing there. On the page
  of a device, `has` is every key that the page has.
  """
  @spec action(screen(), String.t(), [Key.t()]) :: action() | nil
  def action(screen, code, has \\ []) do
    Enum.find_value(spare(has) ++ on(screen), fn {action, buttons} ->
      if code in Enum.map(buttons, &code/1), do: action
    end)
  end

  @doc "Whether an action has a button on this screen."
  @spec on?(screen(), action()) :: boolean()
  def on?(screen, action), do: List.keymember?(on(screen), action, 0)

  defp on(:chat), do: @from_chat
  defp on(:asking), do: @from_chat ++ @asking
  defp on(screen), do: @screens[screen]

  @doc """
  The name of the button for an action, eg `"A"`, or `nil` when it has none. In the chat, the ways to the
  other pages have buttons of their own, and `:chat` in the place of `has` gives those.
  """
  @spec name(action(), [Key.t()] | :chat) :: String.t() | nil
  def name(action, has \\ []), do: action |> names(has) |> List.first()

  @doc "The codes of the buttons for an action, eg `\"KeyA Enter\"`. `has` is as for `name/2`."
  @spec codes(action(), [Key.t()] | :chat) :: String.t()
  def codes(action, has \\ []), do: action |> names(has) |> Enum.map_join(" ", &code/1)

  @doc "The codes of all the buttons that do something on some screen."
  @spec codes() :: String.t()
  def codes do
    @buttons
    |> Map.values()
    |> List.flatten()
    |> Enum.concat(@spare)
    |> Enum.uniq()
    |> Enum.map_join(" ", &code/1)
  end

  defp names(action, :chat), do: Map.new(@from_chat)[action] || []

  defp names(action, has) do
    spare = Map.new(spare(has))
    @buttons[action] || spare[action] || []
  end

  defp spare(has) do
    without = for key <- has, action = {:key, key}, not is_map_key(@buttons, action), do: action
    free = @spare ++ for {key, letter} <- @letters, key not in has, do: letter
    for {action, button} <- Enum.zip(without, free), do: {action, [button]}
  end

  # What a button sends, as `KeyboardEvent.code`. Select and Start are those of a PocketTerm35.
  defp code("Select"), do: "PrintScreen"
  defp code("Start"), do: "Pause"
  defp code(arrow) when arrow in ["Up", "Down", "Left", "Right"], do: "Arrow" <> arrow
  defp code("<"), do: "Comma"
  defp code(">"), do: "Period"
  defp code("?"), do: "Slash"
  defp code("-"), do: "Minus"
  defp code("="), do: "Equal"
  defp code(";"), do: "Semicolon"
  defp code("'"), do: "Quote"
  defp code(<<letter>>) when letter in ?A..?Z, do: "Key" <> <<letter>>
  defp code(<<digit>>) when digit in ?0..?9, do: "Digit" <> <<digit>>
  defp code(key) when key in ["Enter", "Backspace", "Space", "Tab"], do: key
end
