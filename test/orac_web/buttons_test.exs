defmodule OracWeb.ButtonsTest do
  use ExUnit.Case, async: true

  alias Orac.House
  alias Orac.House.{Key, Panel}
  alias OracWeb.Buttons

  # What the buttons of the handheld send, eg those of a PocketTerm35.
  @handheld ~w(ArrowUp ArrowDown ArrowLeft ArrowRight KeyA KeyB KeyX KeyY KeyL KeyR Pause PrintScreen)
  @ways [{:go, :rooms}, {:go, :devices}, {:go, :chat}]

  # The buttons of the page of an activity with every key of a remote, or with these.
  defp remote(has \\ Key.remote()), do: Buttons.of_panel(:remote, [[{:block, :remote}]], has)

  # Those of the page of a device: some single keys above its blocks.
  defp device(alone, blocks, has),
    do: Buttons.of_panel(:device, [single(alone) | for(b <- blocks, do: [{:block, b}])], has)

  defp single(keys), do: for(key <- keys, do: {:key, key, to_string(key)})

  # What each of these buttons does.
  defp does(screen, buttons, action) do
    codes = action |> Buttons.codes(buttons) |> String.split()
    codes |> Enum.map(&Buttons.action(screen, &1, buttons)) |> Enum.uniq()
  end

  describe "the remote" do
    test "invariant: every button of the handheld does something" do
      assert Enum.filter(@handheld, &(Buttons.action(:remote, &1, remote()) == nil)) == []
    end

    test "invariant: each key and each way to another page has a button of its own" do
      keys = for key <- Panel.keys(:remote, Key.remote()), do: {:key, key}
      for action <- @ways ++ keys, do: assert(does(:remote, remote(), action) == [action])
    end

    test "invariant: the names on the keys are the buttons that do the same" do
      for {key, name, codes} <- [
            {:ok, "A", "KeyA Enter"},
            {:channel_down, "Select", "PrintScreen"},
            {:rewind, "<", "Comma"}
          ] do
        assert Buttons.name({:key, key}, remote()) == name
        assert Buttons.codes({:key, key}, remote()) == codes
      end
    end

    # A dim key has its button too, so its word stands where a person knows it.
    test "success: a key keeps its button in an activity that does not have it" do
      assert Enum.sort(remote([:ok, :up])) == Enum.sort(remote())
    end

    test "success: the place for play and pause has one button, also with only one of the two" do
      assert Buttons.name({:key, :play}, remote([:ok, :play])) == "Y"
      assert Buttons.action(:remote, "Space", remote([:ok, :play])) == {:key, :play}
    end
  end

  describe "a device" do
    # The made-up house, with which the app starts. A tile that turns its thing on and off is the key for both.
    @on_and_off [:power_on, :power_off]
    @on_its_tile %{acts: @on_and_off, asks: @on_and_off, opens: []}

    test "invariant: each key of each device in the house has a button of its own" do
      for %{devices: devices} <- House.rooms(),
          %{has: has, panel: panel, push: push} <- devices do
        buttons = Buttons.of_panel(:device, panel.rows, has)
        keys = if :play_pause in has, do: has -- [:play, :pause], else: has
        keys = keys -- @on_its_tile[push]

        for action <- @ways ++ for(key <- keys, do: {:key, key}),
            do: assert(does(:device, buttons, action) == [action])
      end
    end

    test "success: keys with no button of their own take the free ones in the order of the panel" do
      has = [:input_hdmi_1, :subtitles]
      buttons = device(has, [], has)
      assert Buttons.name({:key, :input_hdmi_1}, buttons) == "W"
      assert Buttons.name({:key, :subtitles}, buttons) == "F"
      assert Buttons.name({:key, :subtitles}, device(Enum.reverse(has), [], has)) == "W"
    end

    test "success: Play has the same buttons on a thing with no remote" do
      radio = device([:power, :play], [:volume], [:power, :play | Key.sound()])
      assert Buttons.name({:key, :play}, radio) == "Y"
      assert Buttons.action(:device, "Space", radio) == {:key, :play}
    end

    test "success: with no Rewind on the page, Skip has its buttons" do
      skip = [:skip_back, :skip_forward]
      speaker = device(skip, [:volume], skip ++ Key.sound())
      assert for(key <- skip, do: Buttons.name({:key, key}, speaker)) == ["<", ">"]

      wind = [:rewind, :fast_forward]
      box = device(skip, [:remote], skip ++ Key.remote())
      assert for(key <- wind ++ skip, do: Buttons.name({:key, key}, box)) == ["<", ">", "W", "F"]
    end

    test "success: when those are gone, one takes the letter of a key that the device does not have" do
      others = Key.all() -- Key.remote()
      has = others ++ (Key.remote() -- [:list])
      assert Buttons.action(:device, "KeyT", device(others, [:remote], has)) in keys(others)

      assert Buttons.action(:device, "KeyT", device(others, [:remote], [:list | has])) ==
               {:key, :list}
    end

    test "failure: when no button is free, a key has none" do
      others = Key.all() -- Key.remote()
      buttons = device(others, [:remote], Key.all())
      assert Buttons.name({:key, List.last(others)}, buttons) == nil
      assert Buttons.codes({:key, List.last(others)}, buttons) == ""
    end

    test "success: a key that a person added has a button too" do
      assert Buttons.name({:key, "Prime Video"}, device(["Prime Video"], [], ["Prime Video"])) ==
               "W"
    end
  end

  describe "the blocks" do
    for {block, names} <- [
          volume: [volume_up: "R", mute: "M", volume_down: "L"],
          brightness: [brightness_up: "R", power: "A", brightness_down: "L"],
          speed: [speed_up: "R", power: "A", speed_down: "L"],
          temperature: [temperature_up: "R", temperature_down: "L"],
          position: [position_up: "Up", position_stop: "A", position_down: "Down"],
          colours: [colour_warm: "1", colour_red: "4", colour_purple: "9"]
        ] do
      test "success: the buttons of the block for the #{block}" do
        has = Keyword.keys(unquote(names))
        buttons = device([], [unquote(block)], has)
        assert for(key <- has, do: {key, Buttons.name({:key, key}, buttons)}) == unquote(names)
      end
    end

    test "success: with two levels, the first one has the buttons, and the second one gets free ones" do
      has = Panel.keys(:brightness) ++ Panel.keys(:volume)
      buttons = device([], [:brightness, :volume], has)
      assert Buttons.name({:key, :brightness_up}, buttons) == "R"
      assert Buttons.name({:key, :volume_up}, buttons) == "W"
      assert Buttons.name({:key, :mute}, buttons) == "M"
      for key <- has, do: assert(does(:device, buttons, {:key, key}) == [{:key, key}])
    end

    test "success: a key that the thing does not have leaves its button to one that works" do
      buttons = device([], [:volume, :brightness], [:mute | Panel.keys(:brightness)])
      assert Buttons.name({:key, :brightness_up}, buttons) == "R"
      assert Buttons.action(:device, "KeyR", buttons) == {:key, :brightness_up}
    end
  end

  test "invariant: only the ways to the other pages work while a room does not answer" do
    actions =
      for code <- String.split(Buttons.codes()), do: Buttons.action(:no_answer, code, remote())

    assert actions |> Enum.reject(&is_nil/1) |> Enum.sort() == Enum.sort(@ways)
  end

  test "success: S opens the settings from the rooms, and on a remote it is a key" do
    assert Buttons.action(:rooms, "KeyS") == {:go, :settings}
    assert Buttons.name({:go, :settings}) == "S"
    assert {:key, _key} = Buttons.action(:remote, "KeyS", remote())
  end

  # The whole house has the 0.
  test "success: among the rooms a number is a room, and on a remote it is a key" do
    for number <- 0..9 do
      assert Buttons.action(:rooms, "Digit#{number}") == {:room, number}
      assert Buttons.name({:room, number}) == "#{number}"
    end

    assert Buttons.action(:remote, "Digit3", remote()) == {:key, :digit_3}
  end

  describe "the tiles of a room" do
    # The page of the devices has two keys for all lights of the room together.
    @dims [:brightness_down, :brightness_up]

    test "success: L and R make the lights darker and brighter, and the arrows still move the ring" do
      buttons = Buttons.of_panel(:devices, [single(@dims)], @dims)
      assert Buttons.action(:devices, "KeyL", buttons) == {:key, :brightness_down}
      assert Buttons.action(:devices, "KeyR", buttons) == {:key, :brightness_up}
      assert Buttons.action(:devices, "ArrowUp", buttons) == {:ring, :up}
    end

    test "success: X opens what a tile has more than its push, and on a remote it is Home" do
      for page <- [:devices, :group], do: assert(Buttons.action(page, "KeyX") == :more)
      assert Buttons.action(:remote, "KeyX", remote()) == {:key, :home}
      assert Buttons.name(:more) == "X"
    end

    test "success: a thing with tiles has the ring, and its keys take buttons that are free" do
      buttons = Buttons.of_panel(:group, [[{:block, :brightness}]], Panel.keys(:brightness))
      assert Buttons.action(:group, "KeyA", buttons) == :push
      assert does(:group, buttons, {:key, :power}) == [{:key, :power}]
    end
  end

  test "failure: a button that has no meaning does nothing" do
    assert Buttons.action(:remote, "KeyZ", remote()) == nil
    assert Buttons.action(:idle, "Digit1", remote()) == nil
    assert Buttons.action(:device, "KeyF", device([:subtitles], [], [:subtitles])) == nil
  end

  # What a person types there goes into the words (assets/js/chat.js).
  test "invariant: in the chat, no button that writes something does anything else" do
    actions =
      for code <- String.split(Buttons.codes()),
          do: {code, Buttons.action(:chat, code, remote())}

    works = for {code, action} <- actions, action != nil, into: %{}, do: {code, action}

    assert works == %{
             "Pause" => {:go, :home},
             "Escape" => {:go, :home},
             "Tab" => {:go, :rooms},
             "PrintScreen" => {:go, :devices}
           }
  end

  test "invariant: a question of Claude keeps the ways out, and B says no" do
    for {code, action} <- [
          {"Pause", {:go, :home}},
          {"KeyA", :push},
          {"KeyB", :no},
          {"Escape", :no}
        ],
        do: assert(Buttons.action(:asking, code) == action)
  end

  # B goes home from the page of the rooms. Here it says no.
  test "invariant: a question on a page has its two answers, and no key and no tile of that page" do
    for screen <- [:remote, :idle, :rooms, :settings, :devices, :device, :group] do
      does =
        for code <- String.split(Buttons.codes()),
            action = Buttons.action({:question, screen}, code, remote()),
            uniq: true,
            do: action

      {ways, answers} = Enum.split_with(does, &match?({:go, _page}, &1))
      assert Enum.sort(answers) == [:no, :push, {:ring, :left}, {:ring, :right}]
      assert {screen, {:go, :chat} in ways} == {screen, true}

      for code <- ["KeyB", "Escape"],
          do: assert(Buttons.action({:question, screen}, code, remote()) == :no)
    end
  end

  # B goes home from the rooms and from the settings. Here it takes the card away.
  test "invariant: a card over a page has the ring, its X and a way out, and no key of that page" do
    for screen <- [:rooms, :settings, :devices, :device, :group] do
      does =
        for code <- String.split(Buttons.codes()),
            action = Buttons.action({:card, screen}, code, remote()),
            not match?({:go, _page}, action),
            uniq: true,
            do: action

      arrows = for direction <- [:down, :left, :right, :up], do: {:ring, direction}
      assert Enum.sort(does) == [:more, :no, :push | arrows]

      for code <- ["KeyB", "Escape"],
          do: assert(Buttons.action({:card, screen}, code, remote()) == :no)
    end
  end

  # On a remote, a number is a key of the television. Here it is a room, as on the page of the rooms.
  test "invariant: the list of the rooms has the ring, the numbers and a way out, and no key of the page below it" do
    for screen <- [:remote, :idle, :no_answer, :devices, :device, :group, :chat, :asking] do
      does =
        for code <- String.split(Buttons.codes()),
            action = Buttons.action({:list, screen}, code, remote()),
            not match?({:go, _page}, action),
            uniq: true,
            do: action

      arrows = for direction <- [:down, :left, :right, :up], do: {:ring, direction}
      numbers = for number <- 0..9, do: {:room, number}
      assert Enum.sort(does) == Enum.sort([:no, :push] ++ arrows ++ numbers)

      for code <- ["KeyB", "Escape"],
          do: assert(Buttons.action({:list, screen}, code, remote()) == :no)
    end
  end

  test "success: the page Info has nothing to push, and S goes back to the settings" do
    assert Buttons.action(:info, "KeyA") == nil
    assert Buttons.action(:info, "KeyS") == {:go, :settings}
  end

  test "success: on the first page of a new house, A pushes its one key, and S opens the settings" do
    assert Buttons.action(:first_day, "KeyA") == :push
    assert Buttons.action(:first_day, "KeyS") == {:go, :settings}
  end

  test "failure: before Orac knows what Home Assistant has, that page has nothing to push" do
    assert Buttons.action(:reading, "KeyA") == nil
    assert Buttons.action(:reading, "KeyS") == {:go, :settings}
  end

  # On a page with many ticks, Enter and the space bar are those of the browser.
  test "invariant: on a page with a form, the browser keeps every button but the one that goes back" do
    codes = String.split(Buttons.codes())

    works = fn screen ->
      for code <- codes, action = Buttons.action(screen, code), do: {code, action}
    end

    assert works.(:lamps) == [{"Escape", {:go, :rooms}}]
    assert works.(:phones) == [{"Escape", {:go, :settings}}]
    assert works.(:files) == []

    assert for(screen <- [:lamps, :phones, :files, :rooms], do: Buttons.taken(screen)) ==
             ["Escape", "Escape", "", Buttons.codes()]
  end

  # A computer has this key. The handheld has its B.
  test "success: Escape goes back, also from the page of a thing that has no Back" do
    for screen <- [:rooms, :settings, :info, :devices],
        do: assert(Buttons.action(screen, "Escape") == {:go, :home})

    assert Buttons.action(:remote, "Escape", remote()) == {:key, :back}
    assert Buttons.action(:device, "Escape", device([], [:remote], [:back])) == {:key, :back}

    assert Buttons.action(:device, "Escape", device([:power], [:brightness], [:power])) ==
             {:go, :devices}

    assert Buttons.action(:group, "Escape") == {:go, :devices}
  end

  test "invariant: the names in the chat are the buttons that do the same there" do
    for page <- [:home, :rooms, :devices] do
      assert Buttons.name({:go, page}, :chat) in ~w(Start Tab Select)
      assert Buttons.action(:chat, Buttons.codes({:go, page}, :chat)) == {:go, page}
    end
  end

  # hands.js tells the app only of these.
  test "invariant: the page hears of every button that a panel can give a key" do
    others = Key.all() -- Key.remote()
    buttons = device(others, [:remote], others)
    all = String.split(Buttons.codes())

    for {action, _buttons} <- buttons,
        do: assert(String.split(Buttons.codes(action, buttons)) -- all == [])
  end

  defp keys(keys), do: for(key <- keys, do: {:key, key})
end
