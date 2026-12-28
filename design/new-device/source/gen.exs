# Drew what Orac asks about a new device before somebody built it. The pages have changed since then.
#
# The app does not have these pages yet. So `pages.exs` draws them with the parts of the app, and `new.css` has the style of the
# few new parts. The app runs while this draws, on a made-up home, with a stand-in for Home Assistant and with no port.
#
# Run it at the top of this repo:
#
#     mix assets.build
#     mix run --no-start design/new-device/source/gen.exs <output directory>
#
# Each file goes to `project/` on the canvas. The places of the frames are in `project/canvas.json` there, which this
# script does not write, because a person can move a frame.

Code.require_file("../../source/artboard.exs", __DIR__)
Code.require_file("../../source/keyboard.exs", __DIR__)
Code.require_file("pages.exs", __DIR__)

defmodule Orac.NewDevice.Canvas do
  @moduledoc "The artboards, each as `{file, title, size, body}`."

  alias Orac.Artboard
  alias Orac.NewDevice.Pages

  @class "touch-manipulation overscroll-none bg-(--ground) font-sans font-semibold text-paper select-none"
  @phone {390, 844}
  @computer {1024, 720}

  def artboards do
    phones = [
      {"Main", "No room has anything", :nothing_yet},
      {"First", "After Set them up", :the_first_one},
      {"New-Room", "After New room", :new_room},
      {"Lamps", "After the last room", :lamps},
      {"Some", "Some have a room", :some_have_a_room},
      {"Where", "One new plug", :where_is_it},
      {"What", "After its room", :what_is_it},
      {"Garage", "A room before the answers", :before_the_answers}
    ]

    computers = [
      {"First-Computer", "After Set them up", :the_first_one},
      {"Lamps-Computer", "After the last room", :lamps},
      {"Some-Computer", "Some have a room", :some_have_a_room}
    ]

    Enum.map(phones, &phone/1) ++ Enum.map(computers, &computer/1)
  end

  def stylesheet,
    do: Artboard.stylesheet(File.read!(Path.join(__DIR__, "new.css")) <> Orac.Keyboard.style())

  defp phone({file, title, page}) do
    {w, h} = @phone

    {file, title, @phone,
     ~s|<div class="screen phone #{@class}" style="width: #{w}px; height: #{h}px">#{html(page)}</div>|}
  end

  defp computer({file, title, page}) do
    {w, h} = @computer

    {file, title, @computer,
     ~s|<div class="screen #{@class}" style="width: #{w}px; height: #{h}px">#{html(page)}</div>|}
  end

  defp html(page), do: page |> Pages.html() |> Artboard.clean()
end

case System.argv() do
  [out] ->
    alias Orac.Artboard
    alias Orac.NewDevice.{Canvas, House}

    File.mkdir_p!(out)
    House.start()

    for {file, title, {w, h} = size, body} <- Canvas.artboards() do
      path = Path.join(out, file <> ".dc.html")
      File.write!(path, Artboard.document(title, size, body))
      IO.puts("wrote: #{path}  #{w} x #{h}  #{title}")
    end

    path = Path.join(out, "screens.css")
    File.write!(path, Canvas.stylesheet())
    IO.puts("wrote: #{path}")

  _ ->
    IO.puts(:stderr, "usage: mix run --no-start gen.exs <output directory>")
    System.halt(2)
end
