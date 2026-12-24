defmodule OracWeb.ButtonsTest do
  use ExUnit.Case, async: true

  alias Orac.House
  alias Orac.House.Key
  alias OracWeb.Buttons

  # What the buttons of the handheld send, eg those of a PocketTerm35.
  @handheld ~w(ArrowUp ArrowDown ArrowLeft ArrowRight KeyA KeyB KeyX KeyY KeyL KeyR Pause PrintScreen)

  # A screen has one key for play and pause, where the contract also has one for each.
  @keys Key.remote() -- [:play, :pause]

  test "invariant: every button of the handheld does something on the remote" do
    assert Enum.filter(@handheld, &(Buttons.action(:remote, &1) == nil)) == []
  end

  test "invariant: on the remote each key and each way to another page has a button of its own" do
    for action <- [{:go, :rooms}, {:go, :devices}, {:go, :chat}] ++ Enum.map(@keys, &{:key, &1}) do
      assert [_code | _more] = codes = action |> Buttons.codes() |> String.split()
      assert codes |> Enum.map(&Buttons.action(:remote, &1)) |> Enum.uniq() == [action]
    end
  end

  # The made-up house, with which the app starts.
  test "invariant: each key of each device in the house has a button of its own" do
    for %{devices: devices} <- House.rooms(), %{has: keys} <- devices do
      has = if :play_pause in keys, do: keys -- [:play, :pause], else: keys

      for action <- [{:go, :rooms}, {:go, :devices}, {:go, :chat}] ++ Enum.map(has, &{:key, &1}) do
        assert [_code | _more] = codes = action |> Buttons.codes(has) |> String.split()
        assert codes |> Enum.map(&Buttons.action(:device, &1, has)) |> Enum.uniq() == [action]
      end
    end
  end

  test "success: a key that no remote has takes the first button that is free" do
    has = [:ok, :input_hdmi_1, :subtitles]
    assert Buttons.name({:key, :input_hdmi_1}, has) == "W"
    assert Buttons.name({:key, :subtitles}, has) == "F"
    assert Buttons.name({:key, :subtitles}, [:ok, :subtitles]) == "W"
  end

  test "success: when those are gone, it takes the letter of a key that the device does not have" do
    has = Key.all() -- [:list]
    assert [key] = for(key <- has, Buttons.name({:key, key}, has) == "T", do: key)
    assert Buttons.action(:device, "KeyT", has) == {:key, key}
    assert Buttons.action(:device, "KeyT", Key.all()) == {:key, :list}
  end

  test "failure: when no button is free, a key has none" do
    assert Buttons.name({:key, :subtitles}, Key.all()) == nil
    assert Buttons.codes({:key, :subtitles}, Key.all()) == ""
  end

  test "invariant: the names on the keys are the buttons that do the same" do
    assert Buttons.name({:key, :ok}) == "A"
    assert Buttons.codes({:key, :ok}) == "KeyA Enter"
    assert Buttons.name({:key, :channel_down}) == "Select"
    assert Buttons.codes({:key, :channel_down}) == "PrintScreen"
    assert Buttons.name({:key, :rewind}) == "<"
    assert Buttons.codes({:key, :rewind}) == "Comma"
  end

  test "invariant: only the ways to the other pages work while a room does not answer" do
    actions = for code <- String.split(Buttons.codes()), do: Buttons.action(:no_answer, code)

    assert actions |> Enum.reject(&is_nil/1) |> Enum.sort() == [
             go: :chat,
             go: :devices,
             go: :rooms
           ]
  end

  test "success: in both lists a number is a room, and on a remote it is a key" do
    for list <- [:rooms, :devices], do: assert(Buttons.action(list, "Digit3") == {:room, 3})

    for remote <- [:remote, :device],
        do: assert(Buttons.action(remote, "Digit3") == {:key, :digit_3})

    assert Buttons.name({:room, 3}) == "3"
  end

  test "failure: a button that has no meaning does nothing" do
    assert Buttons.action(:remote, "KeyZ") == nil
    assert Buttons.action(:idle, "Digit1") == nil
    assert Buttons.action(:device, "KeyF", [:ok, :subtitles]) == nil
  end

  # What a person types there goes into the words (assets/js/chat.js).
  test "invariant: in the chat, no button that writes something does anything else" do
    actions = for code <- String.split(Buttons.codes()), do: {code, Buttons.action(:chat, code)}
    works = for {code, action} <- actions, action != nil, into: %{}, do: {code, action}

    assert works == %{
             "Pause" => {:go, :home},
             "Tab" => {:go, :rooms},
             "PrintScreen" => {:go, :devices}
           }
  end

  test "invariant: a question of Claude keeps the ways out, and B says no" do
    for {code, action} <- [{"Pause", {:go, :home}}, {"KeyA", :push}, {"KeyB", :no}],
        do: assert(Buttons.action(:asking, code) == action)
  end

  test "invariant: the names in the chat are the buttons that do the same there" do
    for page <- [:home, :rooms, :devices] do
      assert Buttons.name({:go, page}, :chat) in ~w(Start Tab Select)
      assert Buttons.action(:chat, Buttons.codes({:go, page}, :chat)) == {:go, page}
    end
  end
end
