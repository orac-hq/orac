defmodule OracWeb.SentTextTest do
  use ExUnit.Case, async: true

  alias Orac.House.{Remote, Room}
  alias OracWeb.SentText

  @settling %SentText{room_id: "den", word: :doing}
  @settled %SentText{room_id: "den", word: :ok, settling?: false}

  test "success: the word is for the room that got the text, and for no other" do
    assert {SentText.word(@settled, room("den", :open)),
            SentText.word(@settled, room("attic", :open))} ==
             {:ok, nil}
  end

  test "invariant: while a text goes in, the field stays open, because an Apple TV can say that it closed" do
    assert %{field: :open} = SentText.field(@settling, room("den", :closed))
  end

  test "invariant: it stays open in no other room" do
    assert %{field: :closed} = SentText.field(@settling, room("attic", :closed))
  end

  test "success: when that is over, the field is as the house says it" do
    assert %{field: :closed} = SentText.field(@settled, room("den", :closed))
  end

  test "success: a field that a person opens begins with no word" do
    assert SentText.change(@settled, room("den", :closed), room("den", :open)) == nil
  end

  test "invariant: the word stays while the field stays open, and when it closes" do
    for {before, now} <- [open: :open, open: :closed, closed: :closed],
        do: assert(SentText.change(@settled, room("den", before), room("den", now)) == @settled)
  end

  test "invariant: a field that closes and opens while a text goes in loses no word" do
    assert SentText.change(@settling, room("den", :closed), room("den", :open)) == @settling
  end

  test "success: where nothing takes a text, there is no field" do
    assert {SentText.field(nil, %{room("den", :open) | remote: nil}),
            SentText.field(nil, room("den", nil))} ==
             {nil, nil}
  end

  defp room(id, field) do
    text = field && %{device: "Apple TV", field: field}

    remote = %Remote{
      id: "watch-apple-tv",
      name: "Watch Apple TV",
      state: :on,
      keys: [],
      text: text
    }

    %Room{id: id, name: id, answering?: true, tiles: [], remote: remote, volume: nil}
  end
end
