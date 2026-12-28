defmodule Orac.Files.ActivityTest do
  @moduledoc "The steps of an activity for lights, plugs, groups and rooms, and what Orac says about them."

  use ExUnit.Case, async: true

  alias Orac.Files
  alias Orac.Files.Mistake

  # A hub turns the attic on and off. The shed has only a lamp, and the porch only a bell, so these two have no Off.
  @files %{
    "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.loft_tv\n",
    "home/loft/lamp.device" => "type: light\nentity: light.loft\n",
    "home/attic/tv.device" => "type: tv\nhub: remote.attic\nhub name: TV\n",
    "home/attic/lamp.device" => "type: light\nentity: light.attic\n",
    "home/attic/activities/watch.activity" =>
      "hub: remote.attic\nhub name: Watch TV\nremote: tv\n",
    "home/shed/lamp.device" => "type: light\nentity: light.shed\n",
    "home/porch/bell.device" => "type: switch\nentity: switch.bell\n",
    "home/anywhere/pump.device" => "type: switch\nentity: switch.pump\n",
    "home/anywhere/outside.device" => "type: group\ndevices: porch/bell, pump\n"
  }

  # What Orac reads with this file. A place is a room, or the whole house.
  defp read(place, text, more \\ %{}) do
    path = Enum.join([place, "activities/party.activity"], "/")
    {[house], mistakes} = @files |> Map.merge(more) |> Map.put(path, text) |> Files.read()
    places = [house | house.rooms]

    activity =
      Enum.find_value(places, fn %{activities: all} ->
        Enum.find(all, &(&1.id == place <> "/party"))
      end)

    %{house: house, activity: activity, mistakes: mistakes}
  end

  # What Orac says about the file, each with its line.
  defp says(place, text) do
    for %{line: line, text: said} = mistake <- read(place, text).mistakes do
      assert Path.basename(Mistake.path(mistake)) == "party.activity"
      {line, said}
    end
  end

  defp steps(steps), do: for(%{thing: id, key: key} <- steps, do: {id, key})

  describe "a step" do
    test "success: a light, a plug and a group go on or off, in each room and for the whole house" do
      text = """
      start:
        - tv: On
        - lamp: On
        - attic/lamp: off
        - Outside: On
        - porch/bell: Off
      stop:
        - tv: Off
        - lamp: Off
        - pump: Off
      """

      assert %{activity: activity, mistakes: []} = read("home/loft", text)

      assert steps(activity.start) == [
               {"home/loft/tv", :power_on},
               {"home/loft/lamp", :power_on},
               {"home/attic/lamp", :power_off},
               {"home/outside", :power_on},
               {"home/porch/bell", :power_off}
             ]

      assert steps(activity.stop) == [
               {"home/loft/tv", :power_off},
               {"home/loft/lamp", :power_off},
               {"home/pump", :power_off}
             ]
    end

    test "success: a room goes off, also one with a hub" do
      text = "start:\n  - loft: Off\n  - attic: off\n  - shed/lights: Off\n"
      assert %{activity: activity, mistakes: []} = read("home", text)

      assert steps(activity.start) == [
               {"home/loft", :power_off},
               {"home/attic", :power_off},
               {"home/shed/lights", :power_off}
             ]
    end

    test "success: an activity of a hub has steps for what that hub does not reach" do
      text = "hub: remote.attic\nhub name: Films\nremote: tv\nstart:\n  - lamp: Off\n"
      assert %{activity: activity, mistakes: []} = read("home/attic", text)
      assert {activity.name, activity.hub.name} == {"Films", "Films"}
      assert steps(activity.start) == [{"home/attic/lamp", :power_off}]
    end

    for {place, text, line, says} <- [
          {"home/loft", "start:\n  - lamp: Brighter", 2,
           "a step only turns lamp on or off, like this: - lamp: Off"},
          {"home/loft", "start:\n  - lamp: Louder", 2, "a light has no Louder"},
          {"home/loft", "start:\n  - attic: On", 2,
           "attic is a room, and a room only goes off, like this: - attic: Off"},
          {"home/loft", "start:\n  - shed: Off", 2,
           "shed has no Off, so name its lights, like this: - shed/lights: Off"},
          {"home/loft", "start:\n  - porch: Off", 2, "porch has no Off, so take this line out"},
          {"home/loft", "start:\n  - tv: On\n  - loft: Off", 3,
           "this activity starts something in loft, so take this line out"},
          {"home/loft", "remote: tv\nstart:\n  - loft: Off", 3,
           "this activity starts something in loft, so take this line out"},
          {"home/loft", "start:\n  - tv: On\nstop:\n  - attic: Off", 4,
           "attic is a room, and below stop: only its devices go off, like this: - attic/tv: Off"},
          {"home/loft", "start:\n  - lamp: On\nstop:\n  - lamp: Off", 4,
           "only an activity with a TV, a player or a speaker has an end, so take out stop: and the steps below it"},
          {"home/attic", "hub: remote.attic\nhub name: Films\nstart:\n  - tv: On", 4,
           "the hub knows the steps for this device, so take this line out"},
          {"home/attic", "hub: remote.attic\nhub name: Films\nstart:\n  - attic: Off", 4,
           "this activity starts something in attic, so take this line out"},
          {"home/attic", "start:\n  - loft/tv: On\nstop:\n  - loft/tv: Off", 4,
           "the Off of the hub turns this room off, so take out stop: and the steps below it"},
          {"home/shed", "start:\n  - loft/tv: On\nstop:\n  - loft/tv: Off", 4,
           "this room has no Off, so take out stop: and the steps below it"}
        ] do
      test "failure: #{Path.basename(place)}: #{inspect(text)}" do
        assert [{unquote(line), said}] = says(unquote(place), unquote(text))
        assert String.starts_with?(said, unquote(says))
      end
    end

    # The shed has no Off only because of the typo. Who took out the steps below stop: then would lose right lines.
    for {text, line, says} <- [
          {"remote: tvv\nstop:\n  - loft/tv: Off", 1, "there is no tvv here"},
          {"start:\n  - lofft/tv: On\nstop:\n  - loft/tv: Off", 2, "there is no lofft/tv here"},
          {"start:\n  - loft/tv: Onn\nstop:\n  - loft/tv: Off", 2, "a samsung-tv has no Onn"}
        ] do
      test "failure: beside a typo, a person reads nothing of a room with no Off: #{inspect(text)}" do
        assert [{unquote(line), said}] = says("home/shed", unquote(text))
        assert String.starts_with?(said, unquote(says))
      end
    end

    test "failure: so it is with a typo in another activity of that room" do
      right = "start:\n  - loft/tv: On\nstop:\n  - loft/tv: Off"
      typo = %{"home/shed/activities/watch-tv.activity" => "remote: tvv\n"}
      assert [%{file: file, line: 1}] = read("home/shed", right, typo).mistakes
      assert Path.basename(file) == "watch-tv.activity"
    end

    # The other steps still count.
    test "failure: a step with a mistake is out, and the others work" do
      text = "start:\n  - lamp: On\n  - shed: On\n  - pump: Off\n"
      assert %{activity: activity, mistakes: [_shed]} = read("home/loft", text)
      assert steps(activity.start) == [{"home/loft/lamp", :power_on}, {"home/pump", :power_off}]
    end

    test "success: the message for a room with no Off brings the right line" do
      text = "start:\n  - shed: Off # at night\n"
      assert [%{fix: "  - shed/lights: Off # at night"}] = read("home/loft", text).mistakes

      assert [%{fix: nil}] = read("home/loft", "start:\n  - porch: Off\n").mistakes
    end

    # A Roku has no Off, so this room has none either.
    test "failure: a room with no Off has one message, also when the activity starts something there" do
      roku = %{"home/shed/roku.device" => "type: roku\nentity: media_player.shed\n"}
      says = "shed has no Off, so name its lights, like this: - shed/lights: Off"

      for {place, text} <- [
            {"home/shed", "remote: roku\nstart:\n  - shed: Off\n"},
            {"home/loft", "start:\n  - shed/roku: Home\n  - shed: Off\n"}
          ] do
        assert [%{line: 3, text: ^says, fix: "  - shed/lights: Off"}] =
                 read(place, text, roku).mistakes
      end
    end

    # The type of the TV is wrong, so nobody knows whether the shed has an Off.
    test "invariant: a person first reads about the mistake that is the reason for others" do
      tv = %{"home/shed/tv.device" => "type: samsun-tv\nentity: media_player.shed\n"}
      off = "start:\n  - shed: Off\n"
      stop = "remote: tv\nstart:\n  - tv: On\nstop:\n  - tv: Off\n  - lamp: Off\n"

      for {place, text} <- [{"home", off}, {"home/shed", stop}] do
        assert [mistake] = read(place, text, tv).mistakes
        assert {place, Mistake.path(mistake)} == {place, "home/shed/tv.device"}
      end
    end
  end

  describe "an activity for the whole house" do
    test "success: it has a name, and steps for its start" do
      text = "name: Good Night\nstart:\n  - loft: Off\n  - outside: Off\n"
      assert %{house: house, activity: activity, mistakes: []} = read("home", text)
      assert {activity.name, activity.folder} == {"Good Night", "home"}
      assert steps(activity.start) == [{"home/loft", :power_off}, {"home/outside", :power_off}]
      assert house.activities == [activity]
    end

    test "failure: each line that only a room can have says so" do
      only = "only an activity of a room has this line, so take it out"
      start = "start:\n  - pump: Off"

      assert says("home", "hub: remote.attic\nhub name: Night\n" <> start) ==
               [{1, only}, {2, only}]

      for line <- ["remote: loft/tv", "input: HDMI", "before off: Back"],
          do: assert({line, says("home", "#{line}\n#{start}")} == {line, [{1, only}]})

      assert says("home", start <> "\nstop:\n  - pump: On\n  - loft/lamp: On") == [
               {4, "only an activity of a room has stop:, so take it out with the steps below it"}
             ]

      assert [{3, "write a value after stop:" <> _more}] = says("home", start <> "\nstop:")
    end

    test "failure: with no step, it says how to write one" do
      assert says("home", "name: Night") ==
               [{nil, "write what it does, eg start: and below it a line   - kitchen: Off"}]
    end
  end

  describe "the Off of a room" do
    @amp "type: receiver\nentity: media_player.amp\n"

    # What the porch has for its Off, with these files.
    defp off(files) do
      {[house], []} =
        files
        |> Map.new(fn {file, text} -> {"home/porch/" <> file, text} end)
        |> Map.merge(@files)
        |> Files.read()

      Enum.find(house.rooms, &(&1.id == "home/porch")).off
    end

    test "success: an activity with a receiver alone brings it, and one with only lamps does not" do
      amp = %{"amp.device" => @amp}
      assert off(amp) == nil

      for {text, off} <- [
            {"remote: amp\n", "home/porch/off"},
            {"start:\n  - amp: On\n  - bell: On\n", "home/porch/off"},
            {"start:\n  - bell: On\n", nil},
            {"start:\n  - loft/tv: On\n", nil}
          ],
          do: assert({text, off(Map.put(amp, "activities/a.activity", text))} == {text, off})
    end
  end
end
