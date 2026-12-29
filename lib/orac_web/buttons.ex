defmodule OracWeb.Buttons do
  @moduledoc """
  What each button does, on each screen. A handheld with buttons can open the page too, eg a Raspberry Pi in a
  PocketTerm35, and any keyboard works in the same way.

  This is the one place that says so. The page takes the names on its keys from here too, so a name
  and what its button does cannot differ.

  The small keyboard of the handheld sends the same codes as the buttons above it. So its letter A does
  what the button A does.

  Only on the handheld is Tab a button. On a computer, it leads from part to part, as on any other page (assets/js/tab.js).
  """

  alias Orac.House.{Key, Panel}

  @typedoc """
  What a button asks for:

  - `{:key, key}`: a key of the remote or of a device, down for as long as the button is down.
  - `{:ring, direction}`: the ring moves to the next tile.
  - `:push`: the push of the tile that has the ring, or of the answer that has it.
  - `:more`: the arrow of the tile that has the ring. In the settings, it is the handle of the room that has the ring, and on
    a card about a new device it is the next one.
  - `:no`: the no to a question, or the end of a card without an answer.
  - `:type`: the field for a text on the television.
  - `{:go, page}`: another page. No button goes to the houses, because only the native app has that list. The settings have
    a button only where their key is: on the page of the rooms, and on the page Info, which leads back to them.
  - `{:room, number}`: the room that has this number in the list. The whole house has the 0.
  """
  @type action ::
          {:key, Key.t() | String.t()}
          | {:ring, :up | :down | :left | :right}
          | {:go, :home | :rooms | :devices | :chat | :settings | :houses}
          | {:room, non_neg_integer()}
          | :push
          | :more
          | :no
          | :type

  @typedoc """
  The home page is `:remote` while something runs in its room, `:idle` while nothing does, and `:no_answer` while nothing in
  the room answers.
  `:devices` is the page of the devices of a room, `:device` is the page of one, and `:group` is the page of one that has
  tiles. The chat is `:asking` while Claude waits for a yes or a no, and else `:chat`. Among the `:files` no button does
  anything, because each one can belong to a text, and the same is true for the `:lamps`, a page with many ticks, and for the
  trusted `:phones`, where a person writes a name.
  `:first_day` is the page of a house where nobody has set up anything yet, and `:reading` is the one before Orac knows what
  Home Assistant has. `{:question, screen}` is any other page with a question over it, and `{:card, screen}` is one with a card
  that takes the arrows: about a new device, or to move a room. `{:list, screen}` is a page with the list of the rooms over it.
  """
  @type screen ::
          :remote
          | :idle
          | :no_answer
          | :rooms
          | :settings
          | :info
          | :devices
          | :device
          | :group
          | :chat
          | :asking
          | :files
          | :lamps
          | :phones
          | :first_day
          | :reading
          | {:question, screen()}
          | {:card, screen()}
          | {:list, screen()}

  @typedoc "The keys of one page, each with its buttons, as `of_panel/3` gives them."
  @type of_keys :: [{action(), [button :: String.t()]}]

  # Each action has its buttons. The page shows the name of the first one.
  @to_home {{:go, :home}, ["B", "Backspace", "Escape"]}
  @to_rooms {{:go, :rooms}, ["Tab"]}
  @to_devices {{:go, :devices}, ["D"]}
  @to_chat {{:go, :chat}, ["V"]}
  @to_settings {{:go, :settings}, ["S"]}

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

  # The buttons that each key wants. For each level, R is more and L is less, as for the volume. The nine colours stand as
  # the numbers do.
  @keys [
    {{:key, :up}, ["Up"]},
    {{:key, :down}, ["Down"]},
    {{:key, :left}, ["Left"]},
    {{:key, :right}, ["Right"]},
    {{:key, :ok}, ["A", "Enter"]},
    {{:key, :back}, ["B", "Backspace", "Escape"]},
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
    {{:key, :skip_back}, ["<"]},
    {{:key, :skip_forward}, [">"]},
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
    {{:key, :digit_9}, ["9"]},
    {{:key, :brightness_up}, ["R"]},
    {{:key, :brightness_down}, ["L"]},
    {{:key, :speed_up}, ["R"]},
    {{:key, :speed_down}, ["L"]},
    {{:key, :temperature_up}, ["R"]},
    {{:key, :temperature_down}, ["L"]},
    {{:key, :position_up}, ["Up"]},
    {{:key, :position_stop}, ["A", "Enter"]},
    {{:key, :position_down}, ["Down"]},
    {{:key, :colour_warm}, ["1"]},
    {{:key, :colour_white}, ["2"]},
    {{:key, :colour_cold}, ["3"]},
    {{:key, :colour_red}, ["4"]},
    {{:key, :colour_orange}, ["5"]},
    {{:key, :colour_yellow}, ["6"]},
    {{:key, :colour_green}, ["7"]},
    {{:key, :colour_blue}, ["8"]},
    {{:key, :colour_purple}, ["9"]}
  ]

  @more {:more, ["X"]}
  @no {:no, ["B", "Backspace", "Escape"]}

  @room_numbers for number <- 0..9, do: {{:room, number}, [to_string(number)]}

  @screens %{
    remote: [{:type, ["W"]}, @to_rooms, @to_devices, @to_chat],
    idle: @tiles ++ [@to_rooms, @to_devices, @to_chat],
    no_answer: [@to_rooms, @to_devices, @to_chat],
    rooms: @tiles ++ @room_numbers ++ [@to_settings, @to_home, @to_devices, @to_chat],
    settings: @tiles ++ [@more, @to_home, @to_rooms, @to_devices, @to_chat],
    info: [@to_settings, @to_home, @to_rooms, @to_devices, @to_chat],
    devices: @tiles ++ [@more, @to_home, @to_rooms, @to_chat],
    device: [@to_rooms, @to_devices, @to_chat],
    group: @tiles ++ [@more, @to_rooms, @to_devices, @to_chat],
    files: [],
    lamps: [],
    phones: [],
    first_day: [{:push, ["A", "Enter"]}, @to_settings],
    reading: [@to_settings]
  }

  # On these pages, each key of a keyboard does what it does on any page of a browser.
  @forms [:files, :lamps, :phones]

  # The other pages have no keys.
  @with_keys [:remote, :devices, :device, :group]

  # The two answers to a question. A person can push these without a look, because its ring starts on the no.
  @asking [
    {{:ring, :left}, ["Left"]},
    {{:ring, :right}, ["Right"]},
    {:push, ["A", "Enter"]},
    @no
  ]

  # A card about a new device has as many answers as there are rooms.
  @card @tiles ++ [@more, @no]

  # Each room has the number that it has on the page of the rooms.
  @list @tiles ++ @room_numbers ++ [@no]

  # Where Escape goes on a page that has no other meaning for it. A computer has that key, and there it always leads back.
  @back %{
    chat: {:go, :home},
    device: {:go, :devices},
    group: {:go, :devices},
    lamps: {:go, :rooms},
    phones: {:go, :settings}
  }

  @buttons @screens |> Map.values() |> Enum.concat() |> Enum.uniq()

  # For the keys that want no button, eg the inputs of a television, and for those whose button another key has. There
  # are more of them than letters that are free. So the first one of a page gets the first of these, and so on.
  @spare ["W", "F", "H", "J", "K", "Z", "N", "-", "=", ";", "'"]

  # After those come the letters that no key of the page has, eg "T" when a device has no list.
  @letters for({_key, [<<letter>>]} <- @keys, letter in ?A..?Z, do: <<letter>>) |> Enum.uniq()

  @doc """
  The buttons for the keys of a page, from the rows of its panel.

  Two blocks can want the same button, and then the first one has it. `has` is every key that the device or the activity
  has. A key that it does not have is dim, and stands at the end of the list: its button goes to one that works.
  """
  @spec of_panel(screen(), [[Panel.part()]], [Key.t() | String.t()]) :: of_keys()
  def of_panel(screen, rows, has) do
    not_free = used(on(screen))
    {work, dim} = rows |> wants(has) |> Enum.split_with(fn {{:key, key}, _} -> key in has end)

    given = give(work, not_free)
    free = Enum.uniq(@spare ++ @letters) -- (not_free ++ used(given))
    {given, _free} = Enum.map_reduce(given, free, &spare/2)
    given ++ dim
  end

  # What stands in a block has its button by its place. So the blocks come before the single keys.
  defp wants(rows, has) do
    parts = Enum.concat(rows)
    in_blocks = for {:block, block} <- parts, key <- Panel.keys(block, has), do: want(block, key)
    in_blocks ++ for({:key, key, _word} <- parts, do: want(nil, key))
  end

  defp want(block, :power) when block in [:brightness, :speed],
    do: {{:key, :power}, ["A", "Enter"]}

  defp want(block, key) when key in [:play, :pause],
    do: put_elem(want(block, :play_pause), 0, {:key, key})

  defp want(_block, key), do: List.keyfind(@keys, {:key, key}, 0, {{:key, key}, []})

  # Each key gets what it wants, without what somebody before it has. A key can be on a page twice.
  defp give(wants, not_free) do
    wants
    |> Enum.uniq_by(fn {action, _buttons} -> action end)
    |> Enum.map_reduce(not_free, fn {action, buttons}, not_free ->
      free = buttons -- not_free
      {{action, free}, free ++ not_free}
    end)
    |> elem(0)
  end

  defp spare({action, []}, [button | free]), do: {{action, [button]}, free}
  defp spare(given, free), do: {given, free}

  defp used(given), do: Enum.flat_map(given, fn {_action, buttons} -> buttons end)

  @doc """
  What the button with this code does on a screen, or `nil` when it does nothing there. `keys` has the buttons of the keys
  on the page. On the home page, they work only while an activity runs.
  """
  @spec action(screen(), String.t(), of_keys()) :: action() | nil
  def action(screen, code, keys \\ []) do
    keys = if screen in @with_keys, do: keys, else: []

    Enum.find_value(keys ++ on(screen), back(screen, code), fn {action, buttons} ->
      if code in Enum.map(buttons, &code/1), do: action
    end)
  end

  defp back(screen, "Escape"), do: @back[screen]
  defp back(_screen, _code), do: nil

  @doc "Whether an action has a button on this screen."
  @spec on?(screen(), action()) :: boolean()
  def on?(screen, action), do: List.keymember?(on(screen), action, 0)

  defp on(:chat), do: @from_chat
  defp on(:asking), do: @from_chat ++ @asking

  defp on({:question, screen}), do: over(@asking, screen)
  defp on({:card, screen}), do: over(@card, screen)
  defp on({:list, screen}), do: over(@list, screen)
  defp on(screen), do: @screens[screen]

  # The keys and the tiles of the page wait then. The ways to the other pages work, as far as no answer has their button.
  defp over(answers, screen) do
    not_free = used(answers)
    ways = for {{:go, _page}, _buttons} = way <- on(screen), do: way
    answers ++ Enum.reject(ways, fn {_go, buttons} -> Enum.any?(buttons, &(&1 in not_free)) end)
  end

  @doc """
  The name of the button for an action, eg `"A"`, or `nil` when it has none. For a key, `keys` has the buttons of its page.
  In the chat, the ways to the other pages have buttons of their own, and `:chat` in the place of `keys` gives those.
  """
  @spec name(action(), of_keys() | :chat) :: String.t() | nil
  def name(action, keys \\ []), do: action |> names(keys) |> List.first()

  @doc "The codes of the buttons for an action, eg `\"KeyA Enter\"`. `keys` is as for `name/2`."
  @spec codes(action(), of_keys() | :chat) :: String.t()
  def codes(action, keys \\ []), do: action |> names(keys) |> Enum.map_join(" ", &code/1)

  @doc "The codes of all the buttons that do something on some screen."
  @spec codes() :: String.t()
  def codes do
    (used(@keys) ++ used(@buttons) ++ @spare) |> Enum.uniq() |> Enum.map_join(" ", &code/1)
  end

  @doc """
  The codes that the page takes for itself on this screen. The browser never sees them there, except Tab on a computer.
  """
  @spec taken(screen()) :: String.t()
  def taken(screen) when screen in @forms, do: if(@back[screen], do: "Escape", else: "")
  def taken(_screen), do: codes()

  defp names(action, :chat), do: names(action, @from_chat)

  defp names(action, keys) do
    {_action, buttons} = List.keyfind(keys ++ @buttons, action, 0, {action, []})
    buttons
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
  defp code(key) when key in ["Enter", "Backspace", "Escape", "Space", "Tab"], do: key
end
