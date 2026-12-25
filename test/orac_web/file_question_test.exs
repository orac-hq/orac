defmodule OracWeb.FileQuestionTest do
  use ExUnit.Case, async: true

  alias OracWeb.{FileOwner, FileQuestion, OpenFile}

  defp delete(kind, files, path, comes_back? \\ false) do
    owner = %FileOwner{name: "Lights", kind: kind, files: files}
    question = FileQuestion.delete(owner, path, comes_back?)
    {question.text, question.says}
  end

  test "success: the question names the file" do
    assert delete(:device, ["home/loft/lamp.device"], "home/loft/lamp.device") ==
             {"Delete lamp.device?", nil}
  end

  test "success: it says when Orac makes a new file" do
    assert delete(:device, ["home/loft/lamp.device"], "home/loft/lamp.device", true) ==
             {"Delete lamp.device?", "Orac then makes a new one."}
  end

  test "success: without its own panel, a thing has the standard one" do
    files = ["home/loft/lamp.device", "home/loft/lamp.orac"]

    assert delete(:device, files, "home/loft/lamp.orac") ==
             {"Delete lamp.orac?", "The standard panel then comes back."}
  end

  for {kind, ending} <- [group: "device", activity: "activity"] do
    test "success: the panel of #{kind} goes along, so the question names both" do
      [own, panel] = files = ["home/loft/film.#{unquote(ending)}", "home/loft/film.orac"]

      assert delete(unquote(kind), files, own) ==
               {"Delete film.#{unquote(ending)} and film.orac?", nil}

      assert {"Delete film.orac?", _says} = delete(unquote(kind), files, panel)
    end
  end

  test "success: the panel of a device stays, because the next file uses it" do
    files = ["home/loft/lamp.device", "home/loft/lamp.orac"]
    assert {"Delete lamp.device?", _says} = delete(:device, files, "home/loft/lamp.device")
  end

  test "success: a person who leaves hears the name of the file, when there is one" do
    leave = fn what, path -> FileQuestion.leave(OpenFile.start(what, path, "", ""), :there) end

    assert %{text: "Save lamp.orac?", about: {:leave, :there}} =
             leave.({:panel, "home/loft/lamp"}, "home/loft/lamp.orac")

    assert %{text: "Save this group?"} = leave.({:group, "home/loft", "Films"}, nil)
    assert %{text: "Save this activity?"} = leave.({:activity, "home/loft", ""}, nil)
  end
end
