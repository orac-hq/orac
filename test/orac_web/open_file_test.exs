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

  defp mistake(line, fix), do: %{line: line, text: "is it #{fix}?", fix: fix}
  defp check(mistakes), do: %{mistakes: mistakes, others: [], rooms: [], shows: nil}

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
               OpenFile.checked(typed, @text, check([newer]))
    end

    test "failure: a check of an older text comes too late" do
      typed = OpenFile.type(open(), @text <> "ask: Off\n")
      assert OpenFile.checked(typed, @text, check([mistake(1, "type: light")])) == typed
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
