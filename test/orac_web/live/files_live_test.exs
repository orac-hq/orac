defmodule OracWeb.FilesLiveTest do
  use OracWeb.ConnCase, async: true

  import Orac.TestFiles
  import Orac.TestFolder
  import Orac.TestInventory
  import OracWeb.TestPage, only: [attributes: 3]
  import Phoenix.LiveViewTest

  alias Orac.Chat.Prompt
  alias Orac.{KeptTexts, TestFiles}
  alias OracWeb.TestHouse

  @moduletag :tmp_dir
  @moduletag :capture_log

  @lamp "home/loft/lamp.device"
  @panel "home/loft/loft.orac"
  @text "type: light\nentity: light.loft\n"
  @group "home/loft?new=group"
  @group_text "type: group\ndevices: lamp\n"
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
    %{conn: init_test_session(conn, session), files: files, folder: folder, house: house}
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

  # The same with the name of a new group.
  defp name(page, name, text \\ @group_text),
    do: say(page, "type", @group, %{text: text, name: name})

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

    test "success: a name has the language of the home, and that of a type has none", context do
      %{conn: conn, house: house} = context
      TestHouse.report(house, {:region, %{country: "DE", time_zone: nil, language: "de"}})
      somebody_writes(context, "meta/types/light.orac", "On, Off\n")
      page = open(conn)
      assert has_element?(page, file(@lamp, "[lang=de]"), "Lamp")
      assert has_element?(page, "[id='own-files-of-home/loft'][lang=de]", "Loft")
      refute has_element?(page, file("meta/types/light.orac", "[lang]"))
      assert conn |> open(@panel) |> checked() |> has_element?("#preview [lang=de]", "Lamp")
      refute conn |> open("meta/types/light.orac") |> has_element?("#to-files[lang]")
    end

    test "success: the name of a room opens its panel", %{conn: conn} do
      page = open(conn)
      click(page, "[id='own-files-of-home/loft']")
      assert_patch(page, "/files/" <> @panel)
    end

    test "success: without a file, it opens the page of the room", %{conn: conn} do
      page = open(conn)
      click(page, "[id='own-files-of-home/attic']")
      assert_patch(page, "/files/home/attic")
      assert has_element?(page, "#file-owner", "Attic")
    end

    test "success: the house is there too, before anything belongs to all of it", context do
      somebody_deletes(context, "home/anywhere/lights.orac")
      somebody_deletes(context, "home/anywhere/lights.device")
      page = open(context.conn)
      click(page, ".empty-rooms [id='own-files-of-home']")
      assert_patch(page, "/files/home")
      assert has_element?(page, "#new-group")
    end

    # A person drags the rooms into it on the page Settings (OracWeb.RoomOrder).
    test "success: the rooms stand in the order of this browser, below the whole house", %{
      conn: conn
    } do
      page = conn |> put_connect_params(%{"room_order" => "home%2Floft|home%2Fattic"}) |> open()

      assert attributes(page, "#files > .row", "id") ==
               ["files-of-home", "files-of-home/loft", "files-of-home/attic"]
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

    # The last one is there, but outside of the folder.
    test "failure: a file that is not there brings back the list", context do
      %{conn: conn, folder: folder} = context
      write(folder, "../secret.device", @text)

      for path <- ["home/loft/desk.device", "home/cellar", "../secret.device"],
          do: assert({:error, {:live_redirect, %{to: "/files"}}} = live(conn, "/files/" <> path))
    end

    test "failure: what a strange link has behind an address counts for nothing", %{conn: conn} do
      for name <- ["new", "line", "show"] do
        page = open(conn, "#{@lamp}?#{name}[a]=b")
        assert text(page, ".file-text textarea") == @text
      end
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

    # Also in a browser, where the other pages have only the name of a camera. So the person sees that the file is right.
    @tag more: %{"home/loft/door.device" => "type: camera\nentity: camera.door\n"}
    test "success: the file of a camera shows its tile", %{conn: conn} do
      camera = %{"camera.door" => %{state: "idle", attributes: %{}}}
      states = fn _rooms -> {:ok, Map.merge(@states, camera)} end
      page = conn |> init_test_session(%{"states" => states}) |> open("home/loft/door.device")
      render_async(page)
      assert has_element?(page, "#preview .tile", "Door")
      assert has_element?(page, "#preview .tile [aria-label=Camera]")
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

    # Orac reads such a file too.
    @tag more: %{"home/loft/lamp.ORAC" => "On, Off\n"}
    test "success: an ending in capitals makes no difference", %{conn: conn} do
      page = open(conn, "home/loft/lamp.ORAC")
      click(page, "#delete")
      assert asked(page) == "Delete lamp.ORAC? The standard panel then comes back."
      click(page, "#ask-yes")
      assert_patch(page, "/files/home/loft/lamp.device")
    end

    @tag more: %{"home/loft/lamp.orac" => "On, Off\n", "meta/types/light.orac" => "Brightness\n"}
    test "success: after the panel of one lamp, the one for every light counts", %{conn: conn} do
      page = open(conn, "home/loft/lamp.orac")
      click(page, "#delete")
      assert asked(page) == "Delete lamp.orac? The panel for every light then comes back."
      click(page, "#ask-yes")
      assert_patch(page, "/files/home/loft/lamp.device")
      render_async(page)
      assert has_element?(page, "#preview .levels")
      refute has_element?(page, "#preview .key", "Off")
    end

    test "success: after the panel of a room, the page of the room is there", %{conn: conn} do
      page = open(conn, @panel)
      click(page, "#delete")
      click(page, "#ask-yes")
      assert_patch(page, "/files/home/loft")
      assert has_element?(page, "#change-panel")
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

  describe "a room with no file of its own" do
    test "success: its page shows what Orac makes by itself, and what a person can make", %{
      conn: conn
    } do
      page = open(conn, "home/attic")
      render_async(page)
      assert has_element?(page, "#preview .tile", "Heater")
      assert has_element?(page, "#change-panel", "Change the panel")
      refute has_element?(page, ".file-text")
      refute has_element?(page, "#save")
    end

    test "success: a room with files opens its panel", %{conn: conn} do
      panel = "/files/" <> @panel
      assert {:error, {:live_redirect, %{to: ^panel}}} = live(conn, "/files/home/loft")
    end

    test "success: once somebody has made its panel, that is there", context do
      page = open(context.conn, "home/attic")
      somebody_writes(context, "home/attic/attic.orac", "Heater\n")
      assert_patch(page, "/files/home/attic/attic.orac")
      assert text(page, ".file-text textarea") == "Heater\n"
    end

    @tag :read_only
    test "failure: in a folder that is read-only, nobody makes anything", %{conn: conn} do
      page = open(conn, "home/attic")
      refute has_element?(page, "#change-panel")
      refute has_element?(page, ".new-files")

      assert {:error, {:live_redirect, %{to: "/files/home/attic"}}} =
               live(conn, "/files/home/attic?new=panel")
    end
  end

  describe "a new panel" do
    @own @lamp <> "?new=panel"

    test "success: this one is for the thing alone", %{conn: conn, folder: folder} do
      page = open(conn, @lamp)
      click(page, "#change-panel")
      assert asked(page) == "Change which panel?"
      page |> element("#ask-no", "This one") |> render_click()
      assert_patch(page, "/files/" <> @own)
      assert has_element?(page, ".file-name[aria-current=page]", "lamp.orac")
      assert has_element?(page, "#save[disabled]")
      refute has_element?(page, "#delete")

      type(page, "On, Off\n", @own)
      click(page, "#save")
      assert on_the_disk(folder)["home/loft/lamp.orac"] == "On, Off\n"
      assert_push_event(page, "saved", %{path: "home/loft/lamp.orac", was: @own})
      assert_patch(page, "/files/home/loft/lamp.orac")
      assert has_element?(page, "#delete")
    end

    test "invariant: its field stays when the file gets a path, so a person can go on typing", %{
      conn: conn
    } do
      page = open(conn, @own)
      field = ~s(.file-text[id="text-#{@own}"])
      assert has_element?(page, field <> ~s([data-path="#{@own}"]))
      type(page, "On, Off\n", @own)
      click(page, "#save")
      assert has_element?(page, field <> ~s([data-path="home/loft/lamp.orac"]))
      type(page, "On\n", "home/loft/lamp.orac")
      assert has_element?(page, "#save:not([disabled])")
    end

    test "success: the other one is for every device of the type", %{conn: conn, folder: folder} do
      page = open(conn, @lamp)
      click(page, "#change-panel")
      page |> element("#ask-yes", "Every light") |> render_click()
      assert_patch(page, "/files/#{@lamp}?new=type-panel")
      assert has_element?(page, "#file-owner", "light")

      type(page, "On, Off\n", @lamp <> "?new=type-panel")
      click(page, "#save")
      assert on_the_disk(folder)["meta/types/light.orac"] == "On, Off\n"
      assert_patch(page, "/files/meta/types/light.orac")
    end

    @tag more: %{"meta/types/light.orac" => "Brightness\n"}
    test "success: where the type has a panel already, that one opens", %{conn: conn} do
      page = open(conn, @lamp)
      click(page, "#change-panel")
      click(page, "#ask-yes")
      assert_patch(page, "/files/meta/types/light.orac")
    end

    test "success: a room has only one, so nothing asks", %{conn: conn} do
      page = open(conn, "home/attic")
      click(page, "#change-panel")
      assert_patch(page, "/files/home/attic?new=panel")
      assert text(page, ".file-text textarea") == "Heater\n...\n"
    end

    test "success: a person who has typed nothing can go at once", %{conn: conn} do
      page = open(conn, @own)
      click(page, "#to-files")
      assert_patch(page, "/files")
    end

    test "success: somebody else can be faster, and a person can write over theirs", context do
      %{conn: conn, folder: folder} = context
      page = open(conn, @own)
      type(page, "On\n", @own)
      write(folder, "home/loft/lamp.orac", "Off\n")
      click(page, "#save")
      assert asked(page) == "Somebody else has changed this file."
      click(page, "#ask-yes")
      assert_patch(page, "/files/home/loft/lamp.orac")
      assert on_the_disk(folder)["home/loft/lamp.orac"] == "On\n"
    end

    test "success: or the person takes the one of somebody else", context do
      %{conn: conn, folder: folder} = context
      page = open(conn, @own)
      type(page, "On\n", @own)
      write(folder, "home/loft/lamp.orac", "Off\n")
      click(page, "#save")
      click(page, "#ask-no")
      assert_patch(page, "/files/home/loft/lamp.orac")
      assert text(page, ".file-text textarea") == "Off\n"
      assert on_the_disk(folder)["home/loft/lamp.orac"] == "Off\n"
    end
  end

  describe "a new group" do
    test "success: with a name, it has a file and a page of its own", context do
      %{conn: conn, folder: folder} = context
      page = open(conn, @panel)
      click(page, "#new-group")
      address = @panel <> "?new=group"
      assert_patch(page, "/files/" <> address)
      assert has_element?(page, "#file-owner", "New group")
      assert has_element?(page, ".device-room", "Loft")
      assert has_element?(page, "#save[disabled]")
      render_async(page)
      assert has_element?(page, "#preview")

      say(page, "type", address, %{text: @group_text, name: "Films"})
      click(page, "#save")
      assert on_the_disk(folder)["home/loft/films.device"] == @group_text
      assert_patch(page, "/files/home/loft/films.device")
      assert has_element?(page, "#file-owner", "Films")
      refute has_element?(page, ".its-name")
    end

    test "failure: without a name, nothing is on the disk, and the page says why", context do
      %{conn: conn, folder: folder} = context
      page = open(conn, @group)
      name(page, "", "type: group\ndevices: lamp, tv\n")
      refute page |> checked() |> has_element?("#trouble")
      click(page, "#save")
      assert has_element?(page, "#trouble", "Give it a name with letters.")
      assert on_the_disk(folder) == @files
      name(page, "F")
      refute has_element?(page, "#trouble")
    end

    test "failure: a name that is taken says so before the save", %{conn: conn} do
      page = open(conn, @group)
      name(page, "Lamp")

      assert page
             |> checked()
             |> has_element?("#trouble", "Loft has a file with this name already.")

      name(page, "Lamps")
      refute page |> checked() |> has_element?("#trouble")
    end

    test "success: a name that no file can have goes into the text, also in the field", context do
      %{conn: conn, folder: folder} = context
      page = open(conn, @group)
      name(page, "Film: 1 & 2")
      click(page, "#save")
      path = "home/loft/film-1-2.device"
      text = "name: \"Film: 1 & 2\"\n" <> @group_text
      assert on_the_disk(folder)[path] == text
      assert_push_event(page, "text", %{path: ^path, text: ^text, unsaved: false})
    end

    test "success: a person who leaves can still save it", %{conn: conn, folder: folder} do
      page = open(conn, @group)
      name(page, "Films")
      click(page, "#to-room")
      assert asked(page) == "Save this group?"
      page |> element("#ask-yes", "Save") |> render_click()
      assert_patch(page, "/files/" <> @panel)
      assert Map.has_key?(on_the_disk(folder), "home/loft/films.device")
    end

    test "success: a name comes back with its field, eg after the link was lost", context do
      %{conn: conn, folder: folder} = context
      page = open(conn, @group)
      say(page, "field", @group, %{text: @group_text, name: "Films", mark: ""})
      click(page, "#save")
      assert Map.has_key?(on_the_disk(folder), "home/loft/films.device")
    end

    @tag more: %{"home/cellar/lamp.device" => "type: light\nentity: light.cellar\n"}
    test "failure: when somebody takes the room away, the text stays and the page says so",
         context do
      page = open(context.conn, "home/cellar?new=group")
      say(page, "type", "home/cellar?new=group", %{text: @group_text, name: "Films"})
      somebody_deletes(context, "home/cellar/lamp.device")
      click(page, "#save")
      assert has_element?(page, "#trouble", "This room is gone.")
      assert has_element?(page, ".file-text")
      assert on_the_disk(context.folder) == @files
    end
  end

  test "success: a new activity starts as a text that works", %{conn: conn, folder: folder} do
    page = open(conn, @panel)
    click(page, "#new-activity")
    address = @panel <> "?new=activity"
    assert_patch(page, "/files/" <> address)
    render_async(page)
    refute has_element?(page, ".messages")
    text = text(page, ".file-text textarea")
    say(page, "type", address, %{text: text, name: "Watch Films"})
    click(page, "#save")
    assert on_the_disk(folder)["home/loft/activities/watch-films.activity"] == text
  end

  describe "a new camera" do
    @new_camera @panel <> "?new=camera"
    @camera_text "type: camera\nentity: camera.loft_door\n"
    @camera "home/loft/loft-door.device"

    setup %{conn: conn, files: files} do
      camera = %{"camera.loft_door" => %{state: "idle", attributes: %{}}}
      states = fn _rooms -> {:ok, Map.merge(@states, camera)} end
      page = conn |> init_test_session(%{"states" => states}) |> open(@panel)
      refute has_element?(page, "#new-camera")
      hear(files, [{"loft", "Loft"}], [thing("camera.loft_door", "Loft Door", "loft")])
      click(page, "#new-camera")
      assert_patch(page, "/files/" <> @new_camera)
      %{page: page}
    end

    test "success: with a second push it has a file, and its room has no key for it any more",
         context do
      %{page: page, folder: folder} = context
      assert has_element?(page, "#file-owner", "New camera")
      assert has_element?(page, ".its-name[value='Loft Door']")
      assert text(page, ".file-text textarea") == @camera_text
      assert page |> checked() |> has_element?("#preview .tile", "Loft Door")

      page |> element("#save:not([disabled])") |> render_click()
      assert on_the_disk(folder)[@camera] == "name: Loft Door\n" <> @camera_text
      assert_patch(page, "/files/" <> @camera)
      assert has_element?(page, "#file-owner", "Loft Door")
      assert has_element?(page, "#save[disabled]")
      refute context.conn |> open(@panel) |> has_element?("#new-camera")
    end

    # Claude tells people where a new camera goes.
    test "invariant: Claude calls its key by the words that stand on it", %{conn: conn} do
      words = conn |> open(@panel) |> text("#new-camera") |> String.trim()
      "Made-up house: " <> name = conn |> open() |> page_title()
      assert Prompt.system([], :page) =~ ~s(the page #{name}, with "#{words}")
    end

    # In a browser with no sidebar, Claude tells people the address.
    test "invariant: Claude knows the address of the page" do
      assert Prompt.system([], :page, true) =~ "with #{~p"/files"} at its end"
    end

    test "success: a person who has changed nothing can go at once", context do
      %{page: page, folder: folder} = context
      click(page, "#to-room")
      assert_patch(page, "/files/" <> @panel)
      assert has_element?(page, "#new-camera")
      assert on_the_disk(folder) == @files
    end

    test "success: its file gets the name that the person gives it", context do
      %{page: page, folder: folder} = context
      say(page, "type", @new_camera, %{text: @camera_text, name: "Way In"})
      click(page, "#to-room")
      assert asked(page) == "Save this camera?"
      page |> element("#ask-yes", "Save") |> render_click()
      assert on_the_disk(folder)["home/loft/way-in.device"] == "name: Way In\n" <> @camera_text
    end

    test "success: with No, the name goes too, also for the browser", context do
      %{page: page, folder: folder} = context
      say(page, "type", @new_camera, %{text: @camera_text, name: "Way In"})
      click(page, "#to-room")
      click(page, "#ask-no")
      assert_push_event(page, "text", %{path: @new_camera, name: "Loft Door", unsaved: false})
      assert on_the_disk(folder) == @files
    end

    test "failure: when somebody else is faster, the page of the room is there", context do
      somebody_writes(context, "home/attic/door.device", @camera_text)
      assert_patch(context.page, "/files/" <> @panel)
      refute has_element?(context.page, "#new-camera")
    end
  end

  # One waits in the Loft, one in the empty Garage, and one has no area.
  describe "a new camera in the list" do
    @in_the_loft "[id='new-camera-in-home/loft']"
    @in_the_garage "[id='new-camera-in-home/garage']"

    setup %{conn: conn, files: files} do
      page = open(conn)
      areas = for name <- ["Loft", "Attic", "Garage"], do: {String.downcase(name), name}

      hear(files, areas, [
        thing("camera.tree", "Tree", nil),
        thing("camera.loft_door", "Loft Door", "loft"),
        thing("camera.gate", "Gate", "garage")
      ])

      %{page: page}
    end

    test "success: it is the last tile of its room", %{page: page} do
      assert page |> attributes("[id='files-of-home/loft'] .tile", "id") |> List.last() ==
               "new-camera-in-home/loft"

      assert has_element?(page, @in_the_loft <> ":not([aria-label])", "New camera")
      refute has_element?(page, "[id='files-of-home/attic']", "New camera")
    end

    test "success: an empty room with one stands between the others, as they do", %{page: page} do
      assert attributes(page, "#files > .row", "id") ==
               for(room <- ["", "/attic", "/garage", "/loft"], do: "files-of-home" <> room)

      assert has_element?(page, ".row > .room-key:not(.empty)", "Garage")
      refute has_element?(page, ".empty-rooms")
    end

    test "success: a push opens its file, and after the save it is a thing as the others",
         context do
      %{page: page, folder: folder} = context
      click(page, @in_the_garage)
      assert_patch(page, "/files/home/garage/garage.room?new=camera")
      assert has_element?(page, "#file-owner", "New camera")
      assert has_element?(page, ".its-name[value='Gate']")

      click(page, "#save")
      assert Map.has_key?(on_the_disk(folder), "home/garage/gate.device")
      click(page, "#to-files")
      assert_push_event(page, "show", %{id: "own-files-of-home/garage"})
      assert has_element?(page, file("home/garage/gate.device"), "Gate")
      refute has_element?(page, @in_the_garage)
    end

    @tag :read_only
    test "failure: where nobody can write its file, there is no way to it", %{page: page} do
      refute has_element?(page, "#files", "New camera")
      assert has_element?(page, ".empty-rooms", "Garage")
    end
  end

  describe "the lines that keep the texts of a TV out of Home Assistant" do
    setup %{conn: conn, tmp_dir: tmp, house: house} do
      texts = Path.join(tmp, "data")
      File.mkdir!(texts)
      TestHouse.set_up_the_cellar(house)
      %{conn: init_test_session(conn, %{"texts" => texts}), texts: texts}
    end

    test "success: they are there until a person says that they are in", context do
      page = open(context.conn)
      assert text(page, "#lines-to-copy") == KeptTexts.lines()
      page |> element("#kept-texts button", "Done") |> render_click()
      refute has_element?(page, "#kept-texts")
      refute KeptTexts.kept?(context.texts)
    end

    test "failure: when Orac cannot write that down, they stay, and the card says why", context do
      read_only(context.texts)
      page = open(context.conn)
      page |> element("#kept-texts button", "Done") |> render_click()

      assert has_element?(
               page,
               "#kept-texts",
               "Orac cannot write this down: permission denied."
             )
    end
  end

  test "success: a house with nothing that takes a text does not ask for these lines", context do
    %{conn: conn, tmp_dir: texts} = context
    page = conn |> init_test_session(%{"texts" => texts}) |> open()
    refute has_element?(page, "#kept-texts")
  end

  # The TV in the Cellar takes one.
  test "success: in the made-up house, nobody keeps a text", %{conn: conn, house: house} do
    TestHouse.set_up_the_cellar(house)
    refute conn |> open() |> has_element?("#kept-texts")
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

  # As on the page of the rooms.
  test "success: a house with only a camera has no way to a remote", %{conn: conn, house: house} do
    camera = %{"home/The Attic/door.device" => "type: camera\nentity: camera.door"}
    TestHouse.change_files(house, fn _files -> camera end)
    TestHouse.report(house, {:state, "camera.door", %{state: "idle", attributes: %{}}})
    page = open(conn)
    assert has_element?(page, "#page-rooms")
    refute has_element?(page, "#page-home")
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

  test "invariant: a push that comes too late, when the list is there, does nothing", %{
    conn: conn
  } do
    page = open(conn)

    for {event, push} <- [
          {"new", %{"what" => "group"}},
          {"show_it", %{}},
          {"leave", %{"to" => "room"}},
          {"fix", %{"line" => "1", "fix" => "type: light"}},
          {"save", %{}},
          {"delete", %{}}
        ],
        do: assert(render_click(page, event, push) =~ "own-files-of-home/loft")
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

    test "failure: when Orac cannot read it any more, a yes says so, and the typed text stays",
         context do
      page = open(context.conn, @lamp)
      type(page, "type: light\n")
      write(context.folder, @lamp, "type: tv\n")
      click(page, "#save")
      write(context.folder, @lamp, <<"name: F", 0xFC>>)
      click(page, "#ask-yes")
      assert has_element?(page, "#trouble", "Orac cannot read this file. Save it as UTF-8.")
      assert has_element?(page, "#save:not([disabled])")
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

    test "failure: when Orac cannot read it, a typed text stays, also after it is right again",
         context do
      page = open(context.conn, @lamp)
      type(page, "type: light\n")
      somebody_writes(context, @lamp, <<"name: F", 0xFC>>)
      assert has_element?(page, "#trouble", "Orac cannot read this file. Save it as UTF-8.")
      somebody_writes(context, @lamp, "type: tv\n")
      click(page, "#save")
      page |> element("#ask-yes", "Write over it") |> render_click()
      assert on_the_disk(context.folder)[@lamp] == "type: light\n"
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
