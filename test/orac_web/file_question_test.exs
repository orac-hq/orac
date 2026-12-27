defmodule OracWeb.FileQuestionTest do
  use ExUnit.Case, async: true

  alias OracWeb.{FileOwner, FileQuestion, OpenFile}

  defp delete(paths, opts \\ []) do
    type = %FileOwner{name: "light", kind: :type, files: opts[:type] || []}
    question = FileQuestion.delete(paths, type, opts[:comes_back?] || false)
    {question.text, question.says}
  end

  test "success: the question names the file" do
    assert delete(["home/loft/lamp.device"]) == {"Delete lamp.device?", nil}
  end

  test "success: it says when Orac makes a new file" do
    assert delete(["home/loft/lamp.device"], comes_back?: true) ==
             {"Delete lamp.device?", "Orac then makes a new one."}
  end

  test "success: without its own panel, a thing has the standard one" do
    assert delete(["home/loft/lamp.orac"]) ==
             {"Delete lamp.orac?", "The standard panel then comes back."}
  end

  test "success: when its type has a panel, a thing has that one" do
    assert delete(["home/loft/lamp.orac"], type: ["meta/types/light.orac"]) ==
             {"Delete lamp.orac?", "The panel for every light then comes back."}

    assert delete(["home/loft/lamp.orac"], type: ["meta/types/light.device"]) ==
             {"Delete lamp.orac?", "The standard panel then comes back."}
  end

  test "success: when a panel goes along, the question names both files" do
    assert delete(["home/loft/film.activity", "home/loft/film.orac"]) ==
             {"Delete film.activity and film.orac?", nil}
  end

  test "success: a person who leaves hears the name of the file, when there is one" do
    leave = fn what, path -> FileQuestion.leave(OpenFile.start(what, path, "", ""), :there) end

    assert %{text: "Save lamp.orac?", about: {:leave, :there}} =
             leave.({:panel, "home/loft/lamp"}, "home/loft/lamp.orac")

    assert %{text: "Save this group?"} = leave.({:group, "home/loft", "Films"}, nil)
    assert %{text: "Save this activity?"} = leave.({:activity, "home/loft", ""}, nil)
    assert %{text: "Save this camera?"} = leave.({:camera, "home/loft", "Door"}, nil)
  end
end
