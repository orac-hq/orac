# Drew the page Files before somebody built it. The page has changed since then.
#
# The app does not have this page yet. So `pages.exs` draws it with the parts of the app, and `new.css` has the style of
# the few new parts. The made-up house of this repo runs while this draws, with a stand-in for Home Assistant and with
# no port. Every name in the pictures comes from there.
#
# Run it at the top of this repo:
#
#     mix assets.build
#     mix run --no-start design/files/source/gen.exs <output directory>
#
# Each file goes to `project/` on the canvas. The places of the frames are in `project/canvas.json` there, which this
# script does not write, because a person can move a frame.

Code.require_file("../../source/artboard.exs", __DIR__)
Code.require_file("../../source/keyboard.exs", __DIR__)
Code.require_file("pages.exs", __DIR__)

defmodule Orac.FilesPage.Canvas do
  @moduledoc "The artboards, each as `{file, title, size, body}`."

  alias Orac.Artboard
  alias Orac.FilesPage.Pages

  @class "touch-manipulation overscroll-none bg-(--ground) font-sans font-semibold text-paper select-none"
  @phone {390, 844}
  @computer {1024, 720}

  def artboards do
    phones = [
      {"Way-In", "Rooms, for an administrator", :way_in},
      {"Settings", "Settings, for an administrator", :settings},
      {"Main", "Something is wrong", :all_files},
      {"Wrong-Line", "The wrong line", :wrong_line},
      {"Right-Again", "After Fix it", :right_again},
      {"Typing", "While a person types", :typing},
      {"Which-Panel", "After Change the panel", :which_panel},
      {"Own-Panel", "A panel of its own", :own_panel},
      {"Delete", "After Delete", :delete},
      {"On-No-Page", "A thing that is on no page", :on_no_page},
      {"Room", "After Show it: the files of the room", :of_a_room},
      {"New-Group", "After New group", :new_group},
      {"End", "The end of Files", :end_of_files}
    ]

    computers = [
      {"Files-Computer", "All files", :with_two_mistakes},
      {"Panel-Computer", "The panel of a TV", :tv_panel}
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
    alias Orac.FilesPage.{Canvas, House}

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
