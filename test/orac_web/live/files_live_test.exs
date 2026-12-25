defmodule OracWeb.FilesLiveTest do
  use OracWeb.ConnCase, async: true

  import Orac.TestFiles
  import Orac.TestFolder
  import Orac.TestInventory
  import Phoenix.LiveViewTest

  alias Orac.TestFiles
  alias OracWeb.TestHouse

  @moduletag :tmp_dir
  @moduletag :capture_log

  @lamp "home/loft/lamp.device"
  @panel "home/loft/loft.orac"
  @text "type: light\nentity: light.loft\n"
  @files %{
    @lamp => @text,
    @panel => "Lamp\n",
    "home/loft/tv.device" => "type: samsung-tv\nentity: media_player.loft\n",
    "home/loft/fan.device" => "type: switch\nentity: switch.loft_fan\nshow: no\n",
    "home/attic/heater.device" => "type: switch\nentity: switch.attic\n",
    "home/attic/heater.orac" => "On, Off\n",
    "home/anywhere/lights.device" => "type: group\nall: light\n",
    "home/anywhere/lights.orac" => "...\n",
    "home/garage/garage.room" => ""
  }

  # How the things in these files are.
  @states %{
    "light.loft" => %{state: "on", attributes: %{"supported_color_modes" => ["brightness"]}},
    "media_player.loft" => %{state: "off", attributes: %{}},
    "remote.loft" => %{state: "off", attributes: %{}},
    "switch.loft_fan" => %{state: "off", attributes: %{}},
    "switch.attic" => %{state: "off", attributes: %{}}
  }

  # At the port of the made-up house, everybody may change its files. The test hears what the page asks Home Assistant, and
  # Home Assistant does it.
  setup %{conn: conn, test: test, tmp_dir: tmp} = context do
    folder = Path.join(tmp, "config")
    write(folder, Map.merge(@files, context[:more] || %{}))
    if context[:read_only], do: read_only(folder)
    memory = if context[:follows], do: Path.join(tmp, "files.json")
    files = TestFiles.start(folder, memory: memory)
    owner = self()

    ask = fn type, fields ->
      send(owner, {:asked, type, fields})
      {:ok, %{}}
    end

    states = fn _rooms ->
      send(owner, {:states, self()})
      {:ok, @states}
    end

    house = TestHouse.start(test)
    session = %{"house" => house, "files" => files, "ask" => ask, "states" => states}
    %{conn: init_test_session(conn, session), files: files, folder: folder}
  end

  defp open(conn, path \\ nil) do
    {:ok, page, _html} = live(conn, if(path, do: "/files/" <> path, else: "/files"))
    page
  end

  defp file(path, rest \\ ""), do: ~s([id="file-#{path}"]) <> rest
  defp click(page, selector), do: page |> element(selector) |> render_click()

  # As the browser does it: the field belongs to it, and it says what is in there (assets/js/file_text.js).
  defp say(page, event, path, words),
    do: page |> element(".file-text") |> render_hook(event, Map.put(words, :path, path))

  defp type(page, text, path \\ @lamp), do: say(page, "type", path, %{text: text})

  # The page looks at a text a moment after the last key.
  defp checked(page) do
    send(page.pid, :check)
    render_async(page)
    page
  end

  defp type_and_wait(page, text, path \\ @lamp) do
    type(page, text, path)
    checked(page)
  end

  defp text(page, selector),
    do: page |> element(selector) |> render() |> LazyHTML.from_fragment() |> LazyHTML.text()

  defp asked(page), do: page |> text("#ask-what") |> String.split() |> Enum.join(" ")

  # What somebody else saves meanwhile.
  defp somebody_writes(%{files: files, folder: folder}, path, text) do
    write(folder, path, text)
    pass(files)
  end

  defp somebody_deletes(%{files: files, folder: folder}, path) do
    File.rm!(Path.join(folder, path))
    pass(files)
  end

  describe "all files" do
    test "success: a push on a thing opens its file", %{conn: conn} do
      page = open(conn)
      page |> element(file(@lamp), "Lamp") |> render_click()
      assert_patch(page, "/files/" <> @lamp)
      assert has_element?(page, "#file-owner", "Lamp")
      assert has_element?(page, ".device-room", "Loft")
      assert has_element?(page, ".only-name", "lamp.device")
      assert text(page, ".file-text textarea") == @text
    end

    test "success: what no page shows says so", %{conn: conn} do
      page = open(conn)
      assert has_element?(page, file("home/loft/tv.device", "[aria-label='TV, on no page']"))
      assert has_element?(page, file("home/loft/fan.device", "[aria-label='Fan, on no page']"))
      assert has_element?(page, file(@lamp, ":not([aria-label])"))
    end

    test "success: what Home Assistant does not have says so in a message", context do
      %{conn: conn, files: files} = context
      hear(files, [{"loft", "Loft"}], [thing("light.loft", "Lamp", "loft")])
      page = open(conn)
      tv = file("home/loft/tv.device")
      assert has_element?(page, tv <> ":not([aria-label])")
      page |> element("#mistakes button", "media_player.loft") |> render_click()
      assert has_element?(page, "#file-owner", "TV")
      refute has_element?(page, "#on-no-page")
    end

    test "success: the name of a room opens its panel, and without a file it is only a name",
         %{conn: conn} do
      page = open(conn)
      assert has_element?(page, "[id='files-of-home/attic'] h2", "Attic")
      click(page, "[id='own-files-of-home/loft']")
      assert_patch(page, "/files/" <> @panel)
    end

    test "success: an empty room with a file is there too", %{conn: conn} do
      assert conn |> open() |> has_element?(".empty-rooms button", "Garage")
    end

    test "success: the types come last, when there are any", %{conn: conn} = context do
      page = open(conn)
      refute has_element?(page, "#types")
      somebody_writes(context, "meta/types/light.orac", "On, Off\n")
      assert has_element?(page, "#types " <> file("meta/types/light.orac"), "light")
    end

    test "success: a mistake opens its file at the line", %{conn: conn} = context do
      page = open(conn)
      refute has_element?(page, "#mistakes")
      somebody_writes(context, @lamp, @text <> "colour: red\nnaem: Lantern\n")

      assert has_element?(page, "#mistake-1", "Lamp")
      assert has_element?(page, "#mistake-2 .says-what", "a device has no line naem. Is it name?")
      click(page, "#mistake-2")
      assert_patch(page, "/files/#{@lamp}?line=4")
      assert has_element?(page, ".file-text[data-line='4'][data-wrong='3 4']")
      assert has_element?(page, ".messages .card-file", "Line 3: a device has no line colour")
    end

    test "success: it comes back to the part that opened the file", %{conn: conn} do
      page = open(conn)
      click(page, file(@lamp))
      click(page, "#to-files")
      assert_patch(page, "/files")
      assert_push_event(page, "show", %{id: "file-" <> @lamp})
    end
  end

  describe "one file" do
    test "success: a person types a text and saves it", %{conn: conn, folder: folder} do
      page = open(conn, @lamp)
      assert has_element?(page, "#save[disabled]")
      text = @text <> "ask: Off\n"
      type(page, text)
      assert has_element?(page, "#save:not([disabled])")
      assert on_the_disk(folder)[@lamp] == @text

      click(page, "#save")
      assert on_the_disk(folder)[@lamp] == text
      assert_push_event(page, "saved", %{path: @lamp})
      assert has_element?(page, "#save[disabled]")

      # Else the browser would put the text into the field again, and the caret would go to its end.
      refute_push_event(page, "text", %{})
    end

    test "success: a text with a mistake counts too, and the message comes at once", %{conn: conn} do
      page = open(conn, @lamp)
      type(page, @text <> "colour: red\n")
      click(page, "#save")
      render_async(page)
      assert has_element?(page, ".messages .card-file", "Line 3: a device has no line colour")
      assert has_element?(page, ".file-text[data-wrong='3']")
    end

    test "success: a wrong line keeps its colour until a person changes it",
         %{conn: conn} = context do
      somebody_writes(context, @lamp, @text <> "colour: red\n")
      page = open(conn, @lamp)
      type(page, "# A note\n" <> @text <> "colour: red\n")
      assert has_element?(page, ".file-text[data-wrong='4']")
      assert has_element?(page, ".messages .card-file", "Line 4:")
      type(page, @text <> "name: Red\n")
      assert has_element?(page, ".file-text[data-wrong='']")
      assert has_element?(page, ".messages .card-file", "Line 3:")
    end

    test "success: a thing with a panel has two files", %{conn: conn} do
      page = open(conn, "home/attic/heater.device")
      assert has_element?(page, ".file-name[aria-current=page]", "heater.device")
      page |> element(".file-name", "heater.orac") |> render_click()
      assert_patch(page, "/files/home/attic/heater.orac")
    end

    test "failure: a file that is not there brings back the list", %{conn: conn} do
      for path <- ["home/loft/desk.device", "home/loft", "../secret.device"],
          do: assert({:error, {:live_redirect, %{to: "/files"}}} = live(conn, "/files/" <> path))
    end

    @tag more: %{"home/loft/broken.device" => <<"name: F", 0xFC>>}
    test "failure: a file that nobody can read has a message and no field", %{conn: conn} do
      page = open(conn, "home/loft/broken.device")
      assert has_element?(page, "#trouble", "Orac cannot read this file. Save it as UTF-8.")
      refute has_element?(page, ".file-text")
      refute has_element?(page, ".file-keys")
    end

    @tag :read_only
    test "failure: in a folder that is read-only, a person can only read", %{conn: conn} do
      page = open(conn, "home/loft/fan.device")
      assert has_element?(page, ".file-text textarea[readonly]")
      assert has_element?(page, "#on-no-page", "Fan is on no page.")
      refute has_element?(page, "#show-it")
      refute has_element?(page, ".file-keys")
    end
  end

  describe "what Orac says of a text before anybody saves it" do
    test "success: a file shows what it makes", %{conn: conn} do
      page = open(conn, @lamp)
      render_async(page)
      assert has_element?(page, "#preview #panel .rocker[aria-label='Brightness']")
    end

    test "success: with a mistake that costs the thing, there is a message and no picture", %{
      conn: conn
    } do
      page = conn |> open(@lamp) |> type_and_wait("type: lihgt\nentity: light.loft\n")
      assert has_element?(page, ".messages .card-file", "Line 1:")
      assert has_element?(page, ".file-text[data-wrong='1']")
      refute has_element?(page, "#preview")
    end

    test "success: it looks by itself, a moment after the last key", %{conn: conn} do
      page = open(conn, @lamp)
      assert_receive {:states, _first}
      type(page, @text <> "name: Lantern\n")
      assert_receive {:states, _second}, 5_000
    end

    test "success: a newer text ends the look at an older one", %{conn: conn} do
      owner = self()

      no_answer_yet = fn _rooms ->
        send(owner, {:looks, self()})
        receive do: (:go_on -> {:ok, @states})
      end

      page = conn |> init_test_session(%{"states" => no_answer_yet}) |> open(@lamp)
      assert_receive {:looks, older}
      ended = Process.monitor(older)
      type(page, @text <> "name: Lantern\n")
      send(page.pid, :check)
      assert_receive {:DOWN, ^ended, :process, ^older, _why}
      assert_receive {:looks, newer}
      send(newer, :go_on)
      render_async(page)
      assert has_element?(page, "#preview")
    end

    test "success: a mistake that it makes in another file names what is wrong there", context do
      somebody_writes(context, "home/loft/activities/films.activity", "remote: tv\n")
      page = open(context.conn, "home/loft/tv.device")
      render_async(page)
      refute has_element?(page, ".messages .whose")
      type_and_wait(page, "type: speaker\nentity: media_player.loft\n", "home/loft/tv.device")
      assert has_element?(page, ".messages .card-file .whose", "Films")
    end

    test "success: what somebody else saves counts there too", %{conn: conn} = context do
      page = open(conn, @lamp)
      somebody_writes(context, "meta/types/light.orac", "On, Off\n")
      render_async(page)
      refute has_element?(page, "#preview .rocker")
      assert has_element?(page, "#preview .key", "Off")
    end
  end

  describe "Fix it" do
    @wrong "type:light\nentity: light.loft\n"

    @tag more: %{@lamp => @wrong}
    test "success: it writes the right line, and only a person saves it", context do
      %{conn: conn, folder: folder} = context
      page = open(conn, @lamp)
      page |> element(".messages button", "Fix it") |> render_click()
      assert_push_event(page, "text", %{path: @lamp, text: @text, unsaved: true})
      render_async(page)
      refute has_element?(page, ".messages")
      assert has_element?(page, ".file-text[data-new='1'][data-wrong='']")
      assert has_element?(page, "#preview")
      assert %{@lamp => @wrong} = on_the_disk(folder)

      click(page, "#save")
      assert %{@lamp => @text} = on_the_disk(folder)
    end

    @tag more: %{@lamp => @wrong}
    test "failure: a line that the person has changed stays as it is", %{conn: conn} do
      page = open(conn, @lamp)
      render_async(page)
      type(page, "type:tv\nentity: light.loft\n")
      page |> element(".messages button", "Fix it") |> render_click()
      refute_push_event(page, "text", %{})
    end

    test "failure: where Orac does not know the right line, there is no key", %{conn: conn} do
      page = conn |> open(@lamp) |> type_and_wait("type: light\n")
      assert has_element?(page, ".messages .card-file")
      refute has_element?(page, ".messages button")
    end

    @tag more: %{@lamp => @wrong}, read_only: true
    test "failure: in a folder that is read-only, there is no key", %{conn: conn} do
      page = open(conn, @lamp)
      assert has_element?(page, ".messages .card-file")
      refute has_element?(page, ".messages button")
    end
  end

  describe "a thing on no page" do
    test "success: Show it writes the line into the panel, and only a person saves it",
         %{conn: conn, folder: folder} do
      page = open(conn, "home/loft/tv.device")
      assert has_element?(page, "#on-no-page", "TV is on no page.")
      click(page, "#show-it")
      assert_patch(page, "/files/#{@panel}?show=home%2Floft%2Ftv.device")
      assert has_element?(page, ".file-text[data-new='2']")
      assert text(page, ".file-text textarea") == "Lamp\nTV\n"
      render_async(page)
      assert has_element?(page, "#preview.from-its-end #devices .tile", "TV")
      assert on_the_disk(folder)[@panel] == "Lamp\n"

      click(page, "#save")
      assert on_the_disk(folder)[@panel] == "Lamp\nTV\n"
      assert has_element?(page, ".file-text[data-new='']")
      click(page, "#to-files")
      assert has_element?(page, file("home/loft/tv.device", ":not([aria-label])"))
    end

    test "success: its own file can be the one that hides it", %{conn: conn} do
      page = open(conn, "home/loft/fan.device")
      click(page, "#show-it")
      text = "type: switch\nentity: switch.loft_fan\n"
      assert_push_event(page, "text", %{path: "home/loft/fan.device", text: ^text})
      assert has_element?(page, "#save:not([disabled])")
      render_async(page)
      assert has_element?(page, "#preview .tile", "Fan")
      refute has_element?(page, "#on-no-page")
    end
  end

  describe "the question before a file goes away" do
    test "success: a no keeps the file", %{conn: conn, folder: folder} do
      page = open(conn, @lamp)
      click(page, "#delete")
      assert asked(page) == "Delete lamp.device?"
      page |> element("#ask-no", "No, keep it") |> render_click()
      refute has_element?(page, "#ask")
      assert on_the_disk(folder) == @files
    end

    test "success: after a yes the file is gone, and the list is there", context do
      page = open(context.conn, @lamp)
      click(page, "#delete")
      page |> element("#ask-yes", "Yes, delete it") |> render_click()
      assert_patch(page, "/files")
      refute has_element?(page, file(@lamp))
      assert on_the_disk(context.folder) == Map.delete(@files, @lamp)
    end

    test "success: after its panel, the thing is there", %{conn: conn, folder: folder} do
      page = open(conn, "home/attic/heater.orac")
      click(page, "#delete")
      assert asked(page) == "Delete heater.orac? The standard panel then comes back."
      click(page, "#ask-yes")
      assert_patch(page, "/files/home/attic/heater.device")
      refute Map.has_key?(on_the_disk(folder), "home/attic/heater.orac")
    end

    test "success: the panel of a group goes along", %{conn: conn, folder: folder} do
      page = open(conn, "home/anywhere/lights.device")
      click(page, "#delete")
      assert asked(page) == "Delete lights.device and lights.orac?"
      click(page, "#ask-yes")
      gone = ["home/anywhere/lights.device", "home/anywhere/lights.orac"]
      assert on_the_disk(folder) == Map.drop(@files, gone)
    end

    @tag :follows
    test "success: it says when Orac makes a new file", %{conn: conn, files: files} do
      hear(files, [{"loft", "Loft"}], [thing("light.loft", "Lamp", "loft")])
      page = open(conn, @lamp)
      click(page, "#delete")
      assert asked(page) == "Delete lamp.device? Orac then makes a new one."
    end

    test "failure: when somebody has changed the file a moment ago, it stays", context do
      page = open(context.conn, @lamp)
      click(page, "#delete")
      write(context.folder, @lamp, "type: tv\n")
      click(page, "#ask-yes")
      assert has_element?(page, "#trouble", "Somebody else has changed this file.")
      assert_push_event(page, "text", %{text: "type: tv\n"})
      assert on_the_disk(context.folder)[@lamp] == "type: tv\n"
    end

    test "failure: an answer to an older question does nothing", %{conn: conn, folder: folder} do
      page = open(conn, @lamp)
      click(page, "#delete")
      render_click(page, "answer", %{"to" => "Delete tv.device?", "answer" => "yes"})
      assert has_element?(page, "#ask")
      click(page, "#ask-no")
      render_click(page, "answer", %{"to" => "Delete lamp.device?", "answer" => "yes"})
      assert on_the_disk(folder) == @files
    end
  end

  describe "a person who leaves a text that nobody has saved" do
    @typed @text <> "ask: Off\n"

    setup %{conn: conn} do
      page = open(conn, @lamp)
      type(page, @typed)
      %{page: page}
    end

    test "success: with Save the text is on the disk, and the way goes on", context do
      %{page: page, folder: folder} = context
      click(page, "#to-files")
      assert asked(page) == "Save lamp.device?"
      page |> element("#ask-yes", "Save") |> render_click()
      assert_patch(page, "/files")
      assert on_the_disk(folder)[@lamp] == @typed
    end

    test "success: with No it is gone, also for the browser", %{page: page, folder: folder} do
      click(page, "#page-devices")
      click(page, "#ask-no")
      assert_push_event(page, "text", %{path: @lamp, text: @text})
      assert_redirect(page, "/devices")
      assert on_the_disk(folder) == @files
    end

    test "failure: when the save fails, the person stays with the text", context do
      %{page: page, folder: folder} = context
      read_only(Path.join(folder, "home/loft"))
      click(page, "#to-files")
      click(page, "#ask-yes")
      assert has_element?(page, "#trouble", "Orac cannot write into this folder.")
      assert has_element?(page, "#file-owner", "Lamp")
      assert has_element?(page, "#save:not([disabled])")
    end
  end

  test "success: with nothing to save, nothing asks", %{conn: conn} do
    page = open(conn, @lamp)
    type(page, @text <> "a")
    type(page, @text)
    click(page, "#page-home")
    assert_redirect(page, "/")
  end

  describe "a field that comes back, eg after the link was lost" do
    test "success: what a person had typed can be saved", %{conn: conn, folder: folder} do
      page = open(conn, @lamp)
      typed = @text <> "ask: Off\n"
      say(page, "field", @lamp, %{text: typed, mark: Orac.Files.Folder.mark(@text)})
      click(page, "#save")
      assert on_the_disk(folder)[@lamp] == typed
    end

    test "success: with nothing typed, the field gets the text of now", %{conn: conn} do
      page = open(conn, @lamp)
      say(page, "field", @lamp, %{text: "older", mark: Orac.Files.Folder.mark("older")})
      assert_push_event(page, "text", %{path: @lamp, text: @text})
      assert has_element?(page, "#save[disabled]")
    end
  end

  test "invariant: a word that comes too late goes into no other file", context do
    page = open(context.conn, @lamp)
    click(page, "#to-files")
    click(page, file("home/loft/tv.device"))
    type(page, "a text for the lamp", @lamp)
    assert has_element?(page, "#save[disabled]")
    click(page, "#to-files")
    render_hook(page, "type", %{"path" => @lamp, "text" => "a text for the lamp"})
    render_hook(page, "save", %{})
    assert on_the_disk(context.folder) == @files
  end

  describe "a file that somebody else changes" do
    test "success: the page has the new text, while the person has typed nothing", context do
      page = open(context.conn, @lamp)
      somebody_writes(context, @lamp, "type: tv\n")
      assert_push_event(page, "text", %{path: @lamp, text: "type: tv\n"})
      assert has_element?(page, "#save[disabled]")
    end

    test "success: what the person has typed stays, and the save asks", context do
      page = open(context.conn, @lamp)
      type(page, "type: light\n")
      somebody_writes(context, @lamp, "type: tv\n")
      click(page, "#save")
      assert asked(page) == "Somebody else has changed this file."
      assert on_the_disk(context.folder)[@lamp] == "type: tv\n"
    end

    test "success: with the new one, the person has the text of now", context do
      page = open(context.conn, @lamp)
      type(page, "type: light\n")
      write(context.folder, @lamp, "type: tv\n")
      click(page, "#save")
      page |> element("#ask-no", "Take the new one") |> render_click()
      assert_push_event(page, "text", %{text: @text})
      assert_push_event(page, "text", %{text: "type: tv\n"})
      assert has_element?(page, "#save[disabled]")
    end

    test "success: a person can write over it, also a moment later", context do
      page = open(context.conn, @lamp)
      type(page, "type: light\n")
      write(context.folder, @lamp, "type: tv\n")
      click(page, "#save")
      page |> element("#ask-yes", "Write over it") |> render_click()
      refute has_element?(page, "#ask")
      assert on_the_disk(context.folder)[@lamp] == "type: light\n"
    end

    test "success: when it is gone, the list comes back", context do
      page = open(context.conn, @lamp)
      somebody_deletes(context, @lamp)
      assert_patch(page, "/files")
    end

    test "failure: when it is gone, a typed text stays, with nothing to save it into", context do
      page = open(context.conn, @lamp)
      type(page, "type: light\n")
      somebody_deletes(context, @lamp)
      assert has_element?(page, "#trouble", "This file is gone.")
      assert has_element?(page, ".file-text")
      refute has_element?(page, ".file-keys")
      click(page, "#to-files")
      assert_patch(page, "/files")
    end

    test "failure: a save into a file that is gone says so at once", context do
      page = open(context.conn, @lamp)
      type(page, "type: light\n")
      File.rm!(Path.join(context.folder, @lamp))
      click(page, "#save")
      assert has_element?(page, "#trouble", "This file is gone.")
      refute Map.has_key?(on_the_disk(context.folder), @lamp)
    end
  end

  describe "a thing that is in another room in Home Assistant" do
    @there [{"loft", "Loft"}, {"attic", "Attic"}]
    @question ~s([id="difference-#{@lamp}"])

    setup %{conn: conn, files: files} do
      hear(files, @there, [thing("light.loft", "Lamp", "attic")])
      %{page: open(conn)}
    end

    test "success: with the room of Home Assistant, the file goes there", context do
      %{page: page, folder: folder} = context
      assert has_element?(page, @question, "Where is Lamp?")
      page |> element(@question <> " button", "Home Assistant") |> render_click()
      refute has_element?(page, @question)
      assert on_the_disk(folder)["home/attic/lamp.device"] == @text
    end

    test "success: with the room of the file, the keys wait for Home Assistant", context do
      %{page: page, folder: folder} = context
      page |> element(@question <> " button", "Orac") |> render_click()
      assert_received {:asked, "config/entity_registry/update", %{area_id: "loft"}}
      refute has_element?(page, @question <> " button:not([disabled])")
      assert on_the_disk(folder) == @files

      hear(context.files, @there, [thing("light.loft", "Lamp", "loft")])
      refute has_element?(page, @question)
    end

    test "failure: with a file of this name in the other room, nothing moves", context do
      %{page: page, folder: folder} = context
      write(folder, "home/attic/lamp.device", "type: light\n")
      page |> element(@question <> " button", "Home Assistant") |> render_click()
      assert has_element?(page, @question, "Attic has a file with this name already.")
      assert has_element?(page, @question <> " button:not([disabled])", "Orac")
      assert on_the_disk(folder)[@lamp] == @text
    end

    test "failure: an answer on a thing that is in one room by now changes nothing", context do
      %{page: page, folder: folder} = context
      settle = %{"path" => "home/loft/tv.device", "room" => "home/attic"}
      render_click(page, "settle", settle)
      assert has_element?(page, @question)
      refute_received {:asked, _type, _fields}
      assert on_the_disk(folder) == @files
    end

    @tag :read_only
    test "failure: in a folder that is read-only, only Home Assistant can change", context do
      assert has_element?(context.page, @question <> " button[disabled]", "Home Assistant")
      assert has_element?(context.page, @question <> " button:not([disabled])", "Orac")
    end
  end

  describe "the way in" do
    test "success: the settings open the files", %{conn: conn} do
      {:ok, page, _html} = live(conn, "/settings")
      page |> element("#page-files", "Files") |> render_click()
      assert_redirect(page, "/files")
    end

    test "success: the name of the page leads back to the settings", %{conn: conn} do
      page = open(conn)
      page |> element(".name-key", "Files") |> render_click()
      assert_redirect(page, "/settings")
    end

    test "success: a mistake shows on both keys that lead there, until it is gone",
         %{conn: conn} = context do
      {:ok, rooms, _html} = live(conn, "/rooms")
      {:ok, settings, _html} = live(conn, "/settings")
      refute has_element?(rooms, "#page-settings .sign")
      refute has_element?(settings, "#page-files .sign")

      somebody_writes(context, @lamp, "type:light\n")

      assert has_element?(
               rooms,
               "#page-settings[aria-label='Settings, a file has a mistake'] .sign"
             )

      assert has_element?(settings, "#page-files[aria-label='Files, one has a mistake'] .sign")

      somebody_writes(context, @lamp, @text)
      refute has_element?(rooms, "#page-settings .sign")
      refute has_element?(settings, "#page-files .sign")
    end
  end
end
