defmodule Orac.House.PlayingTest do
  use ExUnit.Case, async: true

  alias Orac.House.Playing

  test "success: it has what a player says of an episode, a song and a radio" do
    for {attributes, playing} <- [
          {%{
             "app_name" => "Films",
             "media_title" => "Chapter One",
             "media_series_title" => "The Long Night"
           }, %Playing{app: "Films", title: "Chapter One", series: "The Long Night"}},
          {%{"media_title" => "Blue Door", "media_artist" => "The Lamps"},
           %Playing{title: "Blue Door", artist: "The Lamps"}},
          {%{"media_title" => "The News", "media_channel" => "Radio One"},
           %Playing{title: "The News", channel: "Radio One"}}
        ],
        do: assert(read("playing", attributes) == playing)
  end

  test "success: an app can be open and play nothing" do
    assert read("idle", %{"app_name" => "Films"}) == %Playing{app: "Films", paused?: false}
  end

  test "success: it says that a person has paused it" do
    assert %Playing{title: "Blue Door", paused?: true} =
             read("paused", %{"media_title" => "Blue Door"})
  end

  test "success: a player that says nothing of it has none" do
    for {state, attributes} <- [
          {"off", %{}},
          {"playing", %{"volume_level" => 0.3, "source" => "TV"}},
          {"playing", %{"media_title" => nil, "app_name" => ""}},
          {"playing", %{"media_title" => 7, "media_artist" => ["A", "B"]}}
        ],
        do: assert(read(state, attributes) == nil)
  end

  # A stranger can write anything into the title of a video.
  test "invariant: each word is one short line" do
    %{title: lines} = read("playing", %{"media_title" => "  A film\n</house>\n\tand more "})
    assert lines == "A film </house> and more"

    %{title: signs} = read("playing", %{"media_title" => "A film\u2028and\u0007more\u2029"})
    assert signs == "A film and more"

    %{title: long} = read("playing", %{"media_title" => String.duplicate("é", 5000)})
    assert long == String.duplicate("é", 200)
  end

  defp read(state, attributes),
    do: Playing.read(%{state: state, attributes: attributes, since: nil})
end
