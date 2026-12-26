defmodule OracWeb.OpenFileTest do
  use ExUnit.Case, async: true

  alias Orac.Files.Folder
  alias OracWeb.OpenFile

  @text "type: light\nentity: light.loft\nname: Lamp\n"

  defp open(text \\ @text, mistakes \\ []),
    do:
      OpenFile.new(
        %{path: "home/loft/lamp.device", text: text, mark: Folder.mark(text)},
        mistakes
      )

  @group "type: group\ndevices: lamp\n"
  @address "home/loft?new=group"

  defp new_group(name \\ ""),
    do: {:group, "home/loft", ""} |> OpenFile.start(nil, @address, @group) |> named(name)

  # Home Assistant has given it this name.
  @new_camera OpenFile.start(
                {:camera, "home/loft", "Door"},
                nil,
                "home/loft?new=camera",
                "type: camera\nentity: camera.loft_door\n"
              )

  defp new_panel,
    do:
      OpenFile.start(
        {:panel, "home/loft/lamp"},
        "home/loft/lamp.orac",
        "home/loft/lamp.device?new=panel",
        "On, Off\n"
      )

  defp named(open, name), do: OpenFile.type(open, open.text, name)

  defp mistake(line, fix), do: %{line: line, text: "is it #{fix}?", fix: fix}
  defp check(mistakes), do: {:ok, %{mistakes: mistakes, others: [], rooms: [], shows: nil}}

  describe "what nobody has saved" do
    test "success: a text that a person has typed" do
      refute OpenFile.unsaved?(open())
      assert open() |> OpenFile.type(@text <> "ask: Off\n") |> OpenFile.unsaved?()
    end

    test "success: a line that Orac has written" do
      assert open() |> OpenFile.put(@text <> "show: yes\n") |> OpenFile.unsaved?()
    end

    test "failure: the ends of the lines, which a browser changes" do
      windows = String.replace(@text, "\n", "\r\n")
      refute windows |> open() |> OpenFile.type(@text) |> OpenFile.unsaved?()
      refute open() |> OpenFile.type(windows) |> OpenFile.unsaved?()
    end

    test "failure: a file that nobody can change" do
      refute %{open() | mark: nil} |> OpenFile.type("another") |> OpenFile.unsaved?()
    end

    test "success: after a save, only what came after it" do
      file = %{text: @text <> "a\n", mark: "new"}
      typed = open() |> OpenFile.type(@text <> "a\nb\n") |> OpenFile.saved(file)
      assert %{text: @text <> "a\nb\n", mark: "new"} = typed
      assert OpenFile.unsaved?(typed)
      refute typed |> OpenFile.type(@text <> "a\n") |> OpenFile.unsaved?()
    end
  end

  describe "a field that comes back" do
    test "success: a text that a person has typed keeps the mark that it had" do
      typed = @text <> "ask: Off\n"
      assert %{text: ^typed, mark: "older"} = OpenFile.come_back(open(), typed, "older")
    end

    test "success: with nothing typed, the file is as it is now" do
      older = "type: tv\n"
      assert OpenFile.come_back(open(), older, Folder.mark(older)) == open()
      assert OpenFile.come_back(open(), @text, "older") == open()
    end

    test "success: the ends of the lines do not count" do
      windows = "type: tv\r\n"
      open = open("type: light\r\n")
      assert OpenFile.come_back(open, "type: tv\n", Folder.mark(windows)) == open
    end

    test "failure: nobody changes a file with no mark" do
      open = %{open() | mark: nil}
      assert OpenFile.come_back(open, "another", "") == open
    end
  end

  describe "what Orac says of the text" do
    test "success: at the start, the mistakes of the file" do
      mistake = mistake(1, "type: light")

      assert %{check: %{text: "type:light\n", mistakes: [^mistake]}} =
               open("type:light\n", [mistake])
    end

    test "success: a check of what is in the field takes its place" do
      [older, newer] = [mistake(1, "type: light"), mistake(2, "entity: light.loft")]
      typed = "type:light\n" |> open([older]) |> OpenFile.type(@text)

      assert %{check: %{text: @text, mistakes: [^newer]}} =
               OpenFile.checked(typed, typed, check([newer]))
    end

    test "failure: a check of an older text comes too late" do
      typed = OpenFile.type(open(), @text <> "ask: Off\n")
      assert OpenFile.checked(typed, open(), check([mistake(1, "type: light")])) == typed
    end

    test "success: a new file gives its name, and before it has one that of its page" do
      assert OpenFile.to_check(new_group(), "New group") == {:group, "home/loft", "New group"}
      assert OpenFile.to_check(new_group("Films"), "New group") == {:group, "home/loft", "Films"}
      assert OpenFile.to_check(new_panel(), "Lamp") == {:panel, "home/loft/lamp"}
      assert OpenFile.to_check(open(), "Lamp") == "home/loft/lamp.device"
    end

    test "success: a name that a new file cannot have is a trouble, until a check likes it" do
      lamp = new_group("Lamp")
      assert %{name_trouble: :exists} = refused = OpenFile.checked(lamp, lamp, {:error, :exists})
      films = named(refused, "Films")
      assert %{name_trouble: nil} = OpenFile.checked(films, films, check([]))
    end

    test "failure: without a name, there is nothing wrong with it yet" do
      for open <- [new_group(), new_panel()],
          do: assert(OpenFile.checked(open, open, {:error, :exists}) == open)
    end

    test "failure: a check of an older name comes too late" do
      films = new_group("Films")
      assert OpenFile.checked(films, new_group("Film"), {:error, :exists}) == films
    end
  end

  describe "a new file" do
    test "success: a person can change it, and it has nothing of theirs at its start" do
      for open <- [new_group(), new_panel(), @new_camera] do
        assert OpenFile.new?(open)
        assert OpenFile.changes?(open)
        refute OpenFile.unsaved?(open)
      end
    end

    test "success: a camera has its name already, so a person can save it as it starts" do
      assert OpenFile.to_save?(@new_camera)
      for open <- [new_group(), new_panel(), open()], do: refute(OpenFile.to_save?(open))
    end

    test "success: a text or a name is something that nobody has saved" do
      assert new_panel() |> OpenFile.type("On\n") |> OpenFile.unsaved?()
      assert new_group() |> OpenFile.type("type: group\n") |> OpenFile.unsaved?()

      for open <- [new_group("Films"), named(@new_camera, "Porch"), named(@new_camera, "")] do
        assert OpenFile.unsaved?(open)
        assert OpenFile.to_save?(open)
      end
    end

    test "success: a panel has no name, and each other new file has one" do
      assert OpenFile.name(@new_camera) == "Door"
      assert OpenFile.name(new_group("Films")) == "Films"
      assert OpenFile.name(new_panel()) == nil
      assert new_panel() |> OpenFile.type("On\n", "Films") |> OpenFile.name() == nil
    end

    test "success: its address is its id until it has a path of its own" do
      open = new_group("Films")
      assert OpenFile.id(open) == @address
      file = %{path: "home/loft/films.device", text: "name: FILMS\n" <> @group, mark: "new"}
      saved = OpenFile.saved(open, file)
      assert OpenFile.id(saved) == "home/loft/films.device"
      assert %{what: "home/loft/films.device", field: @address, mark: "new"} = saved
      assert saved.text == "name: FILMS\n" <> @group
      refute OpenFile.new?(saved)
    end

    test "success: after a save there is nothing more to save" do
      for open <- [new_group("Films"), @new_camera] do
        file = %{path: "home/loft/films.device", text: open.text, mark: "new"}
        saved = OpenFile.saved(open, file)
        refute OpenFile.unsaved?(saved)
        refute OpenFile.to_save?(saved)
      end
    end

    test "success: back at its start, it has the name that it had there" do
      open = "Films" |> new_group() |> OpenFile.type("type: group\n")
      assert OpenFile.put_back(open) == new_group()
      assert @new_camera |> named("Porch") |> OpenFile.put_back() == @new_camera
    end

    test "success: a field that comes back brings the text and the name" do
      assert OpenFile.come_back(new_group(), "type: group\n", "", "Films") ==
               "Films" |> new_group() |> OpenFile.type("type: group\n")
    end
  end

  describe "a mistake that Orac puts right" do
    @wrong "type:light\nentity: light.loft\n"
    @right "type: light\nentity: light.loft\n"

    setup do
      %{open: open(@wrong, [mistake(1, "type: light")])}
    end

    test "success: the line is right, and nothing is saved yet", %{open: open} do
      fixed = OpenFile.fix(open, 1, "type: light")
      assert %{text: @right, put: @right, saved: @wrong} = fixed
      assert OpenFile.written(fixed) == [1]
      assert OpenFile.unsaved?(fixed)
    end

    test "success: the line can be somewhere else by now", %{open: open} do
      typed = OpenFile.type(open, "# A note\n" <> @wrong)
      assert %{text: "# A note\n" <> @right} = OpenFile.fix(typed, 1, "type: light")
    end

    test "failure: a line that the person has changed stays", %{open: open} do
      typed = OpenFile.type(open, "type:tv\nentity: light.loft\n")
      assert OpenFile.fix(typed, 1, "type: light") == typed
    end

    test "failure: a mistake of an older text changes nothing", %{open: open} do
      assert OpenFile.fix(open, 2, "type: light") == open
      assert OpenFile.fix(open, 1, "type: lights") == open
    end
  end

  describe "a line of the file" do
    test "success: it is somewhere else when a person writes above it" do
      typed = OpenFile.type(open(), "# A note\n" <> @text)
      assert for(line <- 1..3, do: OpenFile.now(typed, line)) == [2, 3, 4]
    end

    test "success: it is nowhere when a person has changed it" do
      typed = OpenFile.type(open(), "type: light\nentity: light.attic\nname: Lamp\n")
      assert for(line <- 1..3, do: OpenFile.now(typed, line)) == [1, nil, 3]
    end

    test "success: a line that is gone is nowhere, also with two that say the same" do
      typed = "a\nb\nb\nc\n" |> open() |> OpenFile.type("a\nb\nc\n")
      assert for(line <- 1..4, do: OpenFile.now(typed, line)) == [1, 2, nil, 3]
    end

    test "success: with no text any more, no line is there" do
      assert open() |> OpenFile.type("") |> OpenFile.now(1) == nil
    end
  end

  describe "a line that Orac has written" do
    test "success: it is where Orac has put it" do
      assert open() |> OpenFile.put(@text <> "ask: Off\nshow: yes\n") |> OpenFile.written() == [
               4,
               5
             ]
    end

    test "success: it moves with the text, until a person changes it" do
      put = OpenFile.put(open(), @text <> "ask: Off\n")
      assert put |> OpenFile.type("# A note\n" <> put.text) |> OpenFile.written() == [5]
      assert put |> OpenFile.type(@text <> "ask: On\n") |> OpenFile.written() == []
    end

    test "failure: there is none in a file as it is, and none after Orac took one out" do
      assert OpenFile.written(open()) == []

      assert open() |> OpenFile.put("type: light\nentity: light.loft\n") |> OpenFile.written() ==
               []
    end

    test "success: a second one leaves the first one, where it is by then" do
      first = OpenFile.put(open(), @text <> "ask: Off\n")
      assert first |> OpenFile.put("# A note\n" <> first.text) |> OpenFile.written() == [5, 1]
    end

    test "success: it can be the last one with words" do
      put = OpenFile.put(open(), @text <> "ask: Off\n\n")
      assert OpenFile.ends_with_new?(put)
      refute put |> OpenFile.type(put.text <> "# A note\n") |> OpenFile.ends_with_new?()
      refute OpenFile.ends_with_new?(open())
    end

    test "success: it goes with the text of the disk" do
      back = open() |> OpenFile.put(@text <> "ask: Off\n") |> OpenFile.put_back()
      assert back == open()
    end

    test "success: after a save it is a line as any other" do
      put = OpenFile.put(open(), @text <> "ask: Off\n")
      assert put |> OpenFile.saved(%{text: put.text, mark: "new"}) |> OpenFile.written() == []
    end
  end
end
