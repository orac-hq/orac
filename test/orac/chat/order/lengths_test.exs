defmodule Orac.Chat.Order.LengthsTest do
  use ExUnit.Case, async: true

  alias Orac.Chat.Order.{Lengths, Words}

  test "success: each way to say how long something is has one sign, in seconds" do
    for {said, signs} <- [
          {"ten minutes", "L600"},
          {"10 minutes", "L600"},
          {"a minute", "L60"},
          {"one minute", "L60"},
          {"ninety minutes", "L5400"},
          {"seventy-five minutes", "L4500"},
          {"a minute and a half", "L90"},
          {"two and a half minutes", "L150"},
          {"ten minutes and thirty seconds", "L630"},
          {"half a minute", "L30"},
          {"thirty seconds", "L30"},
          {"half an hour", "L1800"},
          {"a quarter of an hour", "L900"},
          {"three quarters of an hour", "L2700"},
          {"an hour", "L3600"},
          {"two hours", "L7200"},
          {"an hour and a half", "L5400"},
          {"two and a half hours", "L9000"},
          {"an hour and ten minutes", "L4200"},
          {"two hours ten minutes", "L7800"}
        ],
        do: assert({said, signs(said)} == {said, signs})
  end

  test "success: more time has one sign too" do
    for said <- [
          "ten more minutes",
          "another ten minutes",
          "an extra ten minutes",
          "ten extra minutes",
          "ten minutes more",
          "ten minutes longer",
          "ten minutes extra",
          "another ten minutes more"
        ],
        do: assert({said, signs(said)} == {said, "L600 more"})

    for {said, signs} <- [
          {"another minute", "L60 more"},
          {"one more minute", "L60 more"},
          {"another half an hour", "L1800 more"},
          {"another quarter of an hour", "L900 more"},
          {"half an hour longer", "L1800 more"}
        ],
        do: assert({said, signs(said)} == {said, signs})
  end

  # "A second" can be the next one, and "ten more" can be eggs.
  test "invariant: what is no length stays as it is" do
    for said <- [
          "wait a second",
          "ten more",
          "another one",
          "the hour",
          "minutes",
          "zero minutes"
        ] do
      refute signs(said) =~ "L"
    end
  end

  test "success: a person has said so many minutes in any words, also as a number alone beside the sleep" do
    for {said, minutes} <- [
          {"Oh no, ten more minutes please", 10},
          {"I am so tired. Half an hour, Orac?", 30},
          {"Snooze for two hours", 120},
          {"Snooze for twenty", 20},
          {"Snooze twenty", 20},
          {"Let me sleep for another twenty", 20},
          {"Twenty more", 20},
          {"Twenty longer, please", 20}
        ] do
      goes = for count <- 1..180, Lengths.said?(said, count), do: count
      assert {said, goes} == {said, [minutes]}
    end
  end

  test "invariant: a time of the clock, a channel and seconds are no minutes to sleep" do
    for said <- [
          "Snooze",
          "Snooze until eight",
          "Let me sleep till 7:30",
          "Turn to channel 101",
          "It is ten past seven",
          "Ninety seconds more",
          "What is seven times eight?"
        ],
        do:
          assert(
            {said, for(count <- 1..180, Lengths.said?(said, count), do: count)} == {said, []}
          )
  end

  test "success: more time counts in any words, and other lengths do not" do
    for said <- [
          "Can I have five more minutes?",
          "The pasta needs five minutes longer, I think.",
          "Not yet. Add five minutes!"
        ] do
      assert Lengths.more?(said, 300)
      refute Lengths.more?(said, 360)
    end

    for said <- [
          "Five minutes",
          "It has five minutes left",
          "Is there more in five minutes?",
          "Five more"
        ],
        do: refute(Lengths.more?(said, 300))
  end

  defp signs(said) do
    [{words, _question?}] = Words.sentences(said)
    words |> Lengths.digits() |> Enum.join(" ") |> Lengths.signs()
  end
end
