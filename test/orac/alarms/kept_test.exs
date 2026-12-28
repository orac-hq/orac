defmodule Orac.Alarms.KeptTest do
  use ExUnit.Case, async: true

  alias Orac.Alarms.{Alarm, Kept, Ring}

  @since ~U[2026-02-03 20:00:00.123456Z]

  test "success: each kind of an alarm comes back from the file as it was" do
    alarms = [
      %Alarm{id: "a", rings: {:once, ~N[2026-02-04 07:00:00]}, device: "puck", since: @since},
      %Alarm{
        id: "b",
        rings: {:each, [1, 5], ~T[06:30:00]},
        except: [~D[2026-02-06]],
        device: "puck",
        room: "loft",
        since: @since
      },
      %Alarm{id: "c", rings: {:at, @since}, device: "puck", snooze?: true, since: @since}
    ]

    assert {alarms, %{}} |> Kept.text() |> Kept.read() == {:ok, {alarms, %{}}, 0}
  end

  test "success: what rings comes back too" do
    waits = %Ring{id: "a", device: "puck", room: "loft", due: @since, tried?: true}
    seen = %{"light.puck" => "2026-02-01T10:00:00+00:00"}
    over = %Ring{id: "b", device: "other", due: @since, over?: true, none_left?: true}
    rang = %{over | rang: @since, seen: seen}
    rings = %{"puck" => waits, "other" => rang}

    assert {[], rings} |> Kept.text() |> Kept.read() == {:ok, {[], rings}, 0}
  end

  test "success: one that never rang comes back with the reason" do
    ring = %Ring{id: "a", device: "puck", due: @since}

    for why <- Ring.whys() do
      rings = %{"puck" => ring, {:missed, "puck"} => Ring.missed(ring, why)}
      assert {[], rings} |> Kept.text() |> Kept.read() == {:ok, {[], rings}, 0}
    end
  end

  # Else it would count as one that has rung, and nobody would hear of it.
  test "failure: Orac cannot read one that never rang for a reason that it does not know" do
    ring = Ring.missed(%Ring{id: "a", device: "puck", due: @since}, :away)
    text = Kept.text({[], %{Ring.key(ring) => ring}})
    assert text =~ ~s("missed":"away")

    assert text |> String.replace(~s("away"), ~s("no such reason")) |> Kept.read() ==
             {:ok, {[], %{}}, 1}
  end

  # Else one bad entry takes all alarms away, and everybody oversleeps.
  test "failure: what Orac cannot read takes away only itself, and Orac knows how many these are" do
    good = %Alarm{
      id: "a",
      rings: {:once, ~N[2026-02-04 07:00:00]},
      device: "puck",
      since: @since
    }

    rings = %{"puck" => %Ring{id: "b", device: "puck", due: @since}}
    %{"alarms" => [alarm], "rings" => [ring]} = {[good], rings} |> Kept.text() |> Jason.decode!()

    # With a day that nobody has, it would never ring, and Orac would look for that day without an end.
    for entry <- [
          %{},
          "seven",
          %{alarm | "rings" => %{}},
          %{alarm | "rings" => %{"once" => "seven"}},
          %{alarm | "rings" => %{"at" => 7}},
          %{alarm | "rings" => %{"each" => [], "time" => "07:00:00"}},
          %{alarm | "rings" => %{"each" => [8], "time" => "07:00:00"}},
          %{alarm | "since" => nil}
        ] do
      kept = Jason.encode!(%{alarms: [entry, alarm], rings: [%{ring | "due" => nil}, ring]})
      assert {entry, Kept.read(kept)} == {entry, {:ok, {[good], rings}, 2}}
    end
  end

  test "failure: a text that Orac did not write is none" do
    for text <- ["", "[]", "{}", ~s({"alarms": 7})],
        do: assert({text, Kept.read(text)} == {text, :error})
  end
end
