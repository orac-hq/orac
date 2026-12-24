defmodule OracWeb.OpenFileTest do
  use ExUnit.Case, async: true

  alias Orac.Files.Folder
  alias OracWeb.OpenFile

  @text "type: light\nentity: light.loft\nname: Lamp\n"

  defp open(text \\ @text),
    do: OpenFile.new(%{path: "home/loft/lamp.device", text: text, mark: Folder.mark(text)})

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

    test "success: after a save it is a line as any other" do
      put = OpenFile.put(open(), @text <> "ask: Off\n")
      assert put |> OpenFile.saved(%{text: put.text, mark: "new"}) |> OpenFile.written() == []
    end
  end
end
