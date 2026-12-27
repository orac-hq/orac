defmodule Orac.Chat.TomorrowTest do
  use ExUnit.Case, async: true

  alias Orac.Alarms.Day
  alias Orac.Chat.{Call, Tomorrow}

  # A Wednesday.
  @ten_past_one ~N[2026-02-04 01:10:00]
  @each_day Day.names()

  describe "the line for Claude" do
    @wake_me "Wake me at eight tomorrow."

    test "success: until four, tomorrow is mostly the day that has just begun" do
      for now <- [~N[2026-02-04 00:00:00], ~N[2026-02-04 03:59:59]],
          text <- [@wake_me, "I was up early today. No alarm tomorrow."] do
        line = Tomorrow.line(text, now)
        assert line =~ "Wednesday has just begun, so by the calendar tomorrow is Thursday."
        assert line =~ "Then tomorrow is Wednesday: write tomorrow, as they say it"
        assert line =~ "tomorrow is Thursday: write thursday then."
      end
    end

    test "success: from then until seven, it is that day only for who has not slept yet" do
      for now <- [~N[2026-02-04 04:00:00], ~N[2026-02-04 06:59:59]] do
        line = Tomorrow.line(@wake_me, now)
        assert line =~ ~s(they call Wednesday "tomorrow": write wednesday then.)
        assert line =~ "say nothing of it, tomorrow is Thursday."
      end
    end

    # Then "tomorrow" stays the next day, whatever they say of today.
    test "invariant: from four on, there is none for a person who speaks of today too" do
      for text <- [
            "Wake me at seven today, and at eight tomorrow.",
            "Keep today's alarm, and cancel tomorrow's.",
            "Cancel this morning's alarm, and wake me at eight tomorrow.",
            "It's Wednesday, so no alarm. Wake me at eight tomorrow."
          ],
          do: assert({text, Tomorrow.line(text, ~N[2026-02-04 04:30:00])} == {text, nil})
    end

    test "invariant: there is none in the day, and none for a message without that word" do
      for {text, now} <- [
            {@wake_me, ~N[2026-02-04 07:00:00]},
            {@wake_me, ~N[2026-02-03 23:59:59]},
            {"Wake me at eight.", @ten_past_one},
            {"Good night.", ~N[2026-02-04 04:30:00]}
          ],
          do: assert({text, now, Tomorrow.line(text, now)} == {text, now, nil})
    end
  end

  describe "the days that a person means" do
    # If both rang on this Wednesday, nothing would wake the person on Thursday.
    test "success: \"seven today, and eight tomorrow\" is for two days" do
      for {said, calls} <- [
            {"Seven today, and eight tomorrow.",
             &[set("07:00", day: "today"), set("08:00", day: &1)]},
            {"Eight tomorrow and seven today.",
             &[set("08:00", day: &1), set("07:00", day: "today")]},
            {"Seven this morning, and eight tomorrow.",
             &[set("07:00", day: "today"), set("08:00", day: &1)]},
            {"Three this afternoon, and eight tomorrow.",
             &[set("15:00", day: "2026-02-04"), set("08:00", day: &1)]},
            {"On Wednesday at seven, and tomorrow at eight.",
             &[set("07:00", day: "wednesday"), set("08:00", day: &1)]},
            {"Cancel today's alarm, and tomorrow's too.",
             &[alarm(do: "cancel", day: "today"), alarm(do: "cancel", day: &1)]},
            {"No alarms today, but one at eight tomorrow.",
             &[alarm(do: "cancel_all", day: "today"), set("08:00", day: &1)]},
            {"Move today’s alarm to tomorrow.",
             &[alarm(do: "change", old_day: "today", day: &1)]},
            {"Make it eight today, and cancel tomorrow's.",
             &[alarm(do: "change", day: "today", time: "08:00"), alarm(do: "cancel", old_day: &1)]},
            {"Every day at seven, but not today, and at eight tomorrow.",
             &[set("07:00", every: @each_day, except: [but("today"), but(&1, "08:00")])]},
            {"Every day at seven from today on, and tomorrow at eight.",
             &[set("07:00", every: @each_day, first_day: "today"), set("08:00", day: &1)]},
            {"Each day at seven from today on, and tomorrow at eight.",
             &[
               alarm(do: "change", every: @each_day, first_day: "today", time: "07:00"),
               set("08:00", day: &1)
             ]},
            {"Nine today, and from tomorrow on every day at seven.",
             &[set("09:00", day: "today"), set("07:00", every: @each_day, first_day: &1)]}
          ],
          do: assert({said, at_night(said, calls.("tomorrow"))} == {said, calls.("2026-02-05")})
    end

    test "success: it is so too when Claude calls for the second day in its next answer" do
      said = "Seven today, and eight tomorrow."
      {seven, eight} = {set("07:00", day: "today"), &set("08:00", day: &1)}
      assert at_night(said, [eight.("tomorrow")], [seven]) == [eight.("2026-02-05")]
    end

    # On the wrong day, nothing wakes them, or the alarm goes that they want to keep.
    test "invariant: with any other words, it is the day that Claude gives" do
      thursday = set("08:00", day: "thursday")
      tomorrow = set("08:00", day: "tomorrow")
      seven = &set("07:00", day: &1)

      for {said, calls} <- [
            {"I'm staying in bed today. Wake me at eight tomorrow.", [thursday]},
            {"I was up early today. Wake me at eight tomorrow.", [tomorrow]},
            {"At three today, and at eight tomorrow.", [set("03:00", day: "today"), tomorrow]},
            {"Each Wednesday at seven, and at eight tomorrow.",
             [set("07:00", every: ["wednesday"]), tomorrow]},
            # Here only Claude says "today".
            {"Wake me at seven, and once more at eight tomorrow.",
             [set("07:00", day: "today"), tomorrow]},
            # A wish with no day says nothing of today.
            {"What a long day today. Wake me at five for the baby, and at eight tomorrow.",
             [set("05:00", []), tomorrow]},
            {"I was up at five today. Cancel tomorrow's alarm, and wake me at nine.",
             [alarm(do: "cancel", day: "tomorrow"), set("09:00", [])]},
            {"What a day today. Cancel the one at seven, and wake me at eight tomorrow.",
             [alarm(do: "cancel", time: "07:00"), tomorrow]},
            {"I got up early today. Wake me in five hours, and at eight tomorrow.",
             [alarm(do: "set", minutes: 300), tomorrow]},
            # Claude writes "tonight" as today.
            {"What a day today. Cancel tonight's alarm, and wake me at eight tomorrow.",
             [alarm(do: "cancel", day: "today"), tomorrow]},
            # Such a wish has today as its first day, and nobody has said so.
            {"What a day today. Cancel all but Friday's for good, and wake me at eight tomorrow.",
             [alarm(do: "cancel_all", day: "all", except: [but("friday")]), tomorrow]},
            {"Wake me at three tonight, and at eight tomorrow.",
             [set("03:00", day: "today"), tomorrow]},
            {"Wake me at seven, and tomorrow at eight.", [set("07:00", []), thursday]},
            {"Wake me at eight tomorrow.", [thursday]},
            # For something with an end, Claude gives each day.
            {"No alarms this week, except tomorrow.",
             for(day <- ["thursday", "friday"], do: alarm(do: "cancel", day: day))},
            {"Wake me at seven from tomorrow until Friday.",
             Enum.map(["2026-02-04", "2026-02-05", "2026-02-06"], seven)},
            {"Move tomorrow's alarm a day later.",
             [alarm(do: "change", old_day: "tomorrow", day: "thursday")]}
          ],
          do: assert({said, at_night(said, calls)} == {said, calls})
    end

    test "invariant: from four on, and when nobody knows the time, no day changes" do
      for {said, calls} <- [
            {"Seven today, and eight tomorrow.",
             [set("07:00", day: "today"), set("08:00", day: "tomorrow")]},
            {"Wake me at eight tomorrow.", [set("08:00", day: "thursday")]}
          ],
          now <- [~N[2026-02-04 04:00:00], ~N[2026-02-03 23:59:59], nil],
          do: assert(Call.on_their_days(calls, [], said, now) == calls)
    end

    defp at_night(said, calls, called \\ []),
      do: Call.on_their_days(calls, called, said, @ten_past_one)

    defp set(time, words), do: alarm([do: "set", time: time] ++ words)

    defp alarm(words),
      do: read("alarm", Map.new(words, fn {name, value} -> {to_string(name), value} end))

    defp read(tool, input),
      do: Call.read(%{"id" => "call_1", "name" => tool, "input" => input}, [])

    defp but(day, time \\ nil), do: %{"day" => day, "each_week" => false, "time" => time}
  end
end
