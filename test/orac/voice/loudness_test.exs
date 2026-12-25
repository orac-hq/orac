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
    assert %{spoken?: true} = loudness = after_all([{@person, 100}, {@room, 80}])
    assert Loudness.now(loudness) == :quiet
  end

  test "success: it is quiet after 0.7 seconds that are 18 dB below the loudest" do
    said = [{@room, 50}, {@person, 100}]
    assert now(said ++ [{@person - 19, 70}]) == nil
    assert now(said ++ [{@person - 19, 80}]) == :quiet
    assert now(said ++ [{@person - 17, 120}]) == nil
    assert now(said ++ [{@person - 19, 60}, {@person, 1}, {@person - 19, 60}]) == nil
  end

  test "success: 5 dB less for 2.5 seconds is something quieter that goes on" do
    said = [{@room, 50}, {@person, 100}]
    assert now(said ++ [{@person - 6, 220}]) == nil
    assert now(said ++ [{@person - 6, 260}]) == :quieter
    assert now(said ++ [{@person - 4, 500}]) == nil
  end

  # The pause of somebody who thinks is quieter than any words. Without this, the rest of the command would be lost.
  test "success: after a long quiet, it is over only when what comes then gets quieter" do
    goes_on = [{@room, 50}, {@person, 100}, {@room, 200}, {@person, 30}]
    assert now(goes_on) == nil
    assert now(goes_on ++ [{@person - 6, 240}]) == nil
    assert now(goes_on ++ [{@person, 20}, {@person - 6, 260}]) == :quieter
    assert now(goes_on ++ [{@room, 80}]) == :quiet
  end

  test "success: nobody has spoken in a room that is always the same, also in a loud one" do
    for level <- [0, @room, 90], do: assert({level, now([{level, 1_500}])} == {level, nil})
  end

  test "success: a bang is short, or loud only for a moment. A word is neither" do
    assert bang?([{@room, 100}, {@person, 5}, {@person - 10, 5}, {@person - 22, 10}, {@room, 80}])
    refute bang?([{@room, 100}, {@person, 30}, {@room, 80}])
    refute bang?([{@room, 100}, {@person, 5}, {@person - 10, 60}, {@room, 80}])
  end

  test "success: after a knock, only what came later counts, and the quietest moment stays" do
    knock = [{@room, 50}, {@person, 20}, {@room, 80}]
    assert now(knock) == :quiet
    loudness = after_all(knock ++ [{@person - 30, 40}])
    forgotten = Loudness.forget(loudness, 150)

    assert %{count: 40, spoken?: true, quiet_for: 0} = forgotten
    assert_in_delta forgotten.loudest, @person - 30, 0.1
    assert_in_delta forgotten.quietest, @room, 0.1
  end

  test "success: the command is where it is loud, with a part of its length on each side" do
    television = @person - 12
    loudness = after_all([{television, 300}, {@person, 100}, {television, 270}])
    assert Loudness.now(loudness) == :quieter

    # The loudness is that of 0.15 seconds, so the command seems to be 0.11 seconds longer on each side.
    {first, last} = Loudness.command(loudness)
    assert_in_delta first, 300 - 11 - 0.8 * 122, 3
    assert_in_delta last, 400 + 11 + 0.8 * 122, 3
  end

  test "success: the first steps can be left out, and the places are still those of the whole sound" do
    loudness = after_all([{@person - 12, 270}, {@person, 50}, {@person - 12, 270}], 30)
    assert Loudness.now(loudness) == :quieter
    {first, last} = Loudness.command(loudness)
    assert_in_delta first, 30 + 270 - 11 - 0.8 * 72, 3
    assert_in_delta last, 30 + 320 + 11 + 0.8 * 72, 3

    from_the_start = after_all([{@person, 50}, {@person - 12, 260}], 30)
    assert {30, _last} = Loudness.command(from_the_start)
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

  test "success: the power of a sound is the mean square of its samples" do
    assert Loudness.power(<<3::little-signed-16, -4::little-signed-16>>) == 12.5
  end

  defp now(sound), do: sound |> after_all() |> Loudness.now()
  defp bang?(sound), do: sound |> after_all() |> Loudness.bang?()

  defp after_all(sound, before \\ 0) do
    for {level, steps} <- sound, _step <- 1..steps, reduce: Loudness.new(before) do
      loudness -> Loudness.hear(loudness, :math.pow(10, level / 10) - 1)
    end
  end
end
