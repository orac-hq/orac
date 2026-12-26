defmodule Orac.Voice.LoudnessTest do
  use ExUnit.Case, async: true

  alias Orac.Voice.Loudness

  # Levels in decibels. How long each one lasts is in steps of 0.01 seconds.
  @room 20
  @person 70

  test "success: somebody has spoken when 0.15 seconds in all were 10 dB above the quietest" do
    # The level is that of the last 0.05 seconds, so it stays up for a moment.
    refute after_all([{@room, 50}, {@person, 8}, {@room, 60}]).spoken?
    assert after_all([{@room, 50}, {@person, 8}, {@room, 60}, {@person, 8}, {@room, 60}]).spoken?
    refute after_all([{@room, 50}, {@room + 9, 100}]).spoken?
    assert after_all([{@room, 50}, {@room + 11, 100}]).spoken?
  end

  test "success: the quiet can come after the words" do
    refute after_all([{@person, 100}]).spoken?
    assert %{spoken?: true} = loudness = after_all([{@person, 100}, {@room, 100}])
    assert Loudness.now(loudness) == :quiet
  end

  test "success: it is quiet after 0.9 seconds that are 18 dB below the loudest" do
    said = [{@room, 50}, {@person, 100}]
    assert now(said ++ [{@person - 19, 90}]) == nil
    assert now(said ++ [{@person - 19, 100}]) == :quiet
    assert now(said ++ [{@person - 17, 150}]) == nil
    assert now(said ++ [{@person - 19, 80}, {@person, 1}, {@person - 19, 80}]) == nil
  end

  # Beside a fan, it never gets 18 dB softer.
  test "success: it is quiet too when it is less than 8 dB above the quietest" do
    fan = @person - 12
    said = [{fan, 50}, {@person, 100}]
    assert now(said ++ [{fan + 7, 90}]) == nil
    assert now(said ++ [{fan + 7, 100}]) == :quiet
    assert now(said ++ [{fan + 9, 200}]) == nil
  end

  # The person speaks at once, so until then the quietest moment is one of theirs.
  test "success: the quiet begins with the room, and not with an end that is as soft as the quietest moment before" do
    said = [{@person, 100}, {@person - 14, 12}, {@person, 60}, {@person - 12, 30}]
    assert after_all(said).quiet_for > 0
    assert now(said ++ [{@room, 80}]) == nil
    assert now(said ++ [{@room, 100}]) == :quiet
  end

  test "success: 5 dB less for 2.5 seconds is something quieter. For 6 seconds, it can still be the same person" do
    said = [{@room, 50}, {@person, 100}]
    assert now(said ++ [{@person - 6, 220}]) == nil
    assert now(said ++ [{@person - 6, 260}]) == {:quieter, :perhaps}
    assert now(said ++ [{@person - 6, 540}]) == {:quieter, :perhaps}
    assert now(said ++ [{@person - 6, 610}]) == {:quieter, :surely}
    assert now(said ++ [{@person - 4, 800}]) == nil
  end

  test "success: a television that was there before the command is probably what goes on, and after 6 seconds that is sure" do
    said = [{@room, 20}, {@person - 16, 60}, {@person, 100}]
    assert now(said ++ [{@person - 16, 260}]) == {:quieter, :probably}
    assert now(said ++ [{@person - 16, 500}]) == {:quieter, :probably}
    assert now(said ++ [{@person - 16, 610}]) == {:quieter, :surely}
  end

  # What a person says after a long pause can be softer than before. That is the test after the next ones.
  test "success: a television that was there before the command is no person who goes on after a pause" do
    pause = [{@person - 16, 100}, {@room, 100}]
    said = [{@room, 20}, {@person - 16, 60}, {@person, 100}] ++ pause
    assert now(said) == :quiet
    assert now(said ++ [{@person - 16, 260}]) == {:quieter, :probably}
  end

  test "success: what goes on 6 dB louder than the television before the command can be the person" do
    said = [{@room, 20}, {@person - 16, 60}, {@person, 100}]
    assert now(said ++ [{@person - 11, 260}]) == {:quieter, :probably}
    assert now(said ++ [{@person - 9, 260}]) == {:quieter, :perhaps}
  end

  # The person speaks at once. The pauses of the television show how quiet the room is.
  test "success: a television that fills each pause of the command was there before too" do
    television = List.flatten(List.duplicate([{@person - 12, 40}, {@room, 12}], 5))

    for {pause, how_sure} <- [{@person - 12, :probably}, {@room, :perhaps}] do
      said = [{@person, 50}, {pause, 30}, {@person, 50}]

      assert {pause, now(said ++ television ++ [{@person - 12, 20}])} ==
               {pause, {:quieter, how_sure}}
    end
  end

  # With all steps of the last 2.5 seconds, it would be 5.5 dB less.
  # With the wake word right before the command, there is no moment before it in which a television could be heard.
  test "success: when it was quiet for a quarter of a second after the first word, nothing was there to fill that pause" do
    for {pause, how_sure} <- [{24, :probably}, {30, :perhaps}] do
      said = [{@person, 160}, {@person - 12, 50}, {@room, pause}, {@person - 12, 180}]
      assert {pause, now(said)} == {pause, {:quieter, how_sure}}
    end
  end

  # In half a second of a sentence there is no pause yet, and that is no sign of a television.
  test "success: what filled the pauses of the person is known only after a second in which they can have made one" do
    said = [{@person, 100}, {@person - 12, 50}, {@room, 12}]
    assert now(said ++ [{@person - 12, 180}]) == {:quieter, :perhaps}
    assert now(said ++ [{@person - 12, 195}]) == {:quieter, :probably}
  end

  test "success: the pauses between short words are no sign that something quieter goes on" do
    list = List.flatten(List.duplicate([{@room, 60}, {@person, 24}], 10))
    assert at_each_step([{@room, 50}, {@person, 100}] ++ list) == [nil]
  end

  test "success: from the few sounds of somebody who makes long pauses, it says nothing for 6 seconds" do
    few = List.flatten(List.duplicate([{@room, 85}, {@person - 6, 6}], 8))
    loudness = after_all([{@room, 50}, {@person, 100}] ++ few)
    assert at_each_step([{@room, 50}, {@person, 100}] ++ Enum.take(few, 12)) == [nil]
    assert Loudness.now(loudness) == {:quieter, :surely}
  end

  # The pause of somebody who thinks is quieter than any words. Without this, the rest of the command would be lost.
  test "success: after a long quiet, it is over only when what comes then gets quieter" do
    goes_on = [{@room, 50}, {@person, 100}, {@room, 200}, {@person, 30}]
    assert now(goes_on) == nil
    assert now(goes_on ++ [{@person - 6, 240}]) == nil
    assert now(goes_on ++ [{@person, 20}, {@person - 6, 260}]) == {:quieter, :perhaps}
    assert now(goes_on ++ [{@room, 100}]) == :quiet
  end

  test "success: nobody has spoken in a room that is always the same, also in a loud one" do
    for level <- [0, @room, 90], do: assert({level, now([{level, 1_500}])} == {level, nil})
  end

  test "success: what sounds after the command can be the person when it is 8 dB above the quietest" do
    said = [{@room, 50}, {@person, 100}, {@room, 40}]
    assert_in_delta still_for(said), 40, 5
    assert still_for(said ++ [{@room + 9, 30}]) == 0
    assert_in_delta still_for(said ++ [{@room + 9, 30}, {@room + 7, 60}]), 60, 5
  end

  test "success: it can be the person only when it is 6 dB louder than the television before the command" do
    television = @person - 25
    said = [{@room, 20}, {television, 60}, {@person, 100}]
    assert_in_delta still_for(said ++ [{television + 5, 50}]), 50, 5
    assert still_for(said ++ [{television + 7, 50}]) == 0
  end

  test "success: a bang is short, or loud only for a moment. A word is neither" do
    assert bang?([{@room, 100}, {@person, 5}, {@person - 10, 5}, {@person - 22, 10}, {@room, 80}])
    refute bang?([{@room, 100}, {@person, 30}, {@room, 80}])
    refute bang?([{@room, 100}, {@person, 5}, {@person - 10, 60}, {@room, 80}])
  end

  # When a device turns its microphone on, there can be only zeros at first.
  test "success: a sound of only zeros at the start is no quiet room, and the places are still those of the whole sound" do
    refute after_all([{0, 50}, {@room, 100}]).spoken?
    loudness = after_all([{0, 50}, {@room, 50}, {@person, 50}, {@room, 100}], 30)
    assert %{before: 80, count: 200, quietest: quietest} = loudness
    assert_in_delta quietest, @room, 0.1
    assert Loudness.now(loudness) == :quiet
    assert %{first: 131} = Loudness.measure(loudness)

    # Some devices bring only zeros between the words too. There, the quiet is as good as in any other room.
    gate = after_all([{0, 50}, {@person, 50}, {0, 100}])
    assert %{spoken?: true, quietest: +0.0} = gate
    assert Loudness.now(gate) == :quiet
  end

  test "success: a bang is one too beside a fan, and after a sound of only zeros" do
    bang = [{@person, 5}, {@person - 10, 5}, {@person - 22, 10}]

    for before <- [[{@person - 18, 50}], [{0, 50}, {@room, 50}]] do
      assert {before, bang?(before ++ bang ++ [List.last(before)])} == {before, true}
      refute bang?(before ++ [{@person, 30}, List.last(before)])
    end
  end

  test "success: after a knock, only what came later counts, and the quietest moment stays" do
    knock = [{@room, 50}, {@person, 20}, {@room, 100}]
    assert now(knock) == :quiet
    loudness = after_all(knock ++ [{@person - 30, 40}])
    forgotten = Loudness.forget(loudness, 170)

    assert %{count: 40, spoken?: true, quiet_for: 0} = forgotten
    assert_in_delta forgotten.loudest, @person - 30, 0.1
    assert_in_delta forgotten.quietest, @room, 0.1
  end

  test "success: beside a television, the command is where it is loud, with half of its length on each side" do
    television = @person - 12
    loudness = after_all([{@room, 20}, {television, 280}, {@person, 100}, {television, 270}])

    # The loudness is that of 0.15 seconds, so the command seems to be 0.14 seconds longer on each side.
    {first, last} = Loudness.command(loudness)
    assert_in_delta first, 300 - 14 - 64, 3
    assert_in_delta last, 400 + 14 + 64, 3
  end

  test "success: the end of somebody who gets softer is louder than the television, so it belongs to the command" do
    television = @person - 15
    softer = {@person - 8, 200}
    said = [{@room, 20}, {television, 280}, {@person, 100}, softer, {television, 270}]
    {first, last} = Loudness.command(after_all(said))

    assert_in_delta first, 300 - 14 - 164, 3
    assert_in_delta last, 600 + 14 + 164, 3
  end

  test "success: the first steps can be left out, and the places are still those of the whole sound" do
    television = @person - 12
    said = [{@room, 20}, {television, 250}, {@person, 50}, {television, 270}]
    {first, last} = Loudness.command(after_all(said, 30))

    assert_in_delta first, 30 + 270 - 14 - 39, 3
    assert_in_delta last, 30 + 320 + 14 + 39, 3
  end

  # What goes on can still be the person, eg somebody who walks away.
  test "success: with nothing there before the person, the command is the whole sound" do
    loudness = after_all([{@room, 50}, {@person, 50}, {@person - 12, 260}], 30)
    assert Loudness.command(loudness) == {0, 30 + 360}
  end

  test "success: it measures how somebody has said a command" do
    said = [
      {@room, 50},
      {@person, 100},
      {@room, 40},
      {@person, 60},
      {@person - 12, 50},
      {@room, 110}
    ]

    # The level is that of the last 0.05 seconds, so a pause seems to be a little shorter.
    assert %{first: 81, last: 330, pause: 36, softer: softer} =
             said |> after_all(30) |> Loudness.measure()

    assert_in_delta softer, 12, 0.1

    assert %{first: 51, last: 80, pause: 0, softer: +0.0} =
             [{@room, 50}, {@person, 30}, {@room, 80}] |> after_all() |> Loudness.measure()

    assert [{@room, 500}] |> after_all() |> Loudness.measure() == nil
  end

  # Some microphones add the same number to each sample.
  test "success: the power is the mean square of how far the samples are from their mean" do
    for offset <- [0, 300, -3_000] do
      sound = for sample <- [3, -4, 8, 1], into: "", do: <<offset + sample::little-signed-16>>
      assert Loudness.power(sound) == 18.5
    end
  end

  defp now(sound), do: sound |> after_all() |> Loudness.now()
  defp still_for(sound), do: sound |> after_all() |> Loudness.still_for()
  defp bang?(sound), do: sound |> after_all() |> Loudness.bang?()

  defp after_all(sound, before \\ 0),
    do: sound |> powers() |> Enum.reduce(Loudness.new(before), &hear/2)

  # What it was after each step, with the same one only once.
  defp at_each_step(sound) do
    sound
    |> powers()
    |> Enum.scan(Loudness.new(), &hear/2)
    |> Enum.map(&Loudness.now/1)
    |> Enum.dedup()
  end

  defp hear(power, loudness), do: Loudness.hear(loudness, power)

  defp powers(sound),
    do: for({level, steps} <- sound, _step <- 1..steps, do: :math.pow(10, level / 10) - 1)
end
