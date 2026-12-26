defmodule Orac.Chat.ClockWordsTest do
  use ExUnit.Case, async: true

  alias Orac.Chat.ClockWords

  test "success: a time goes as people say it, to the minute" do
    for {time, words} <- [
          {~T[00:00:00], "midnight"},
          {~T[00:01:00], "one minute past twelve in the morning"},
          {~T[07:00:00], "seven in the morning"},
          {~T[07:07:00], "seven minutes past seven in the morning"},
          {~T[07:10:00], "ten past seven in the morning"},
          {~T[09:15:00], "quarter past nine in the morning"},
          {~T[11:59:00], "one minute to twelve in the morning"},
          {~T[12:00:00], "noon"},
          {~T[12:05:00], "five past twelve in the afternoon"},
          {~T[13:30:00], "half past one in the afternoon"},
          {~T[17:45:00], "quarter to six in the afternoon"},
          {~T[17:55:00], "five to six in the afternoon"},
          {~T[18:00:00], "six in the evening"},
          {~T[20:40:00], "20 to nine in the evening"},
          {~T[21:59:00], "one minute to ten in the evening"},
          {~T[22:00:00], "ten at night"},
          {~T[23:46:00], "14 minutes to twelve at night"}
        ],
        do: assert({time, ClockWords.time_and_part(time)} == {time, words})
  end

  # As a clock on a wall, which goes on when the minute is over.
  test "success: a minute that has begun counts from its start" do
    assert ClockWords.time_and_part(~N[2026-02-03 11:59:59]) ==
             "one minute to twelve in the morning"
  end

  test "success: the time and the part of the day stand alone too" do
    for {time, words, part} <- [
          {~T[21:10:00], "ten past nine", "evening"},
          {~T[22:10:00], "ten past ten", "night"},
          {~T[12:00:00], "noon", nil}
        ],
        do:
          assert(
            {time, ClockWords.time(time), ClockWords.part(time)} ==
              {time, words, part}
          )
  end
end
