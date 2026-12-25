defmodule Orac.KeptTextsTest do
  use ExUnit.Case, async: true

  import Orac.TestFolder

  alias Orac.KeptTexts

  @moduletag :tmp_dir

  @administrator %{id: "a", administrator?: true}

  test "success: Home Assistant keeps the texts until an administrator says that the lines are in",
       %{
         tmp_dir: folder
       } do
    assert KeptTexts.kept?(folder)
    assert KeptTexts.stopped(@administrator, folder) == :ok
    refute KeptTexts.kept?(folder)
    assert KeptTexts.stopped(@administrator, folder) == :ok
  end

  test "failure: nobody else can say so", %{tmp_dir: folder} do
    assert KeptTexts.stopped(%{id: "b", administrator?: false}, folder) == {:error, :not_allowed}
    assert KeptTexts.stopped(%{id: nil, administrator?: false}, folder) == {:error, :not_allowed}
    assert KeptTexts.kept?(folder)
  end

  test "failure: when Orac cannot write the answer down, it says why, and the texts count as kept",
       %{
         tmp_dir: folder
       } do
    read_only(folder)

    assert KeptTexts.stopped(@administrator, folder) ==
             {:error, "Orac cannot write this down: permission denied."}

    assert KeptTexts.kept?(folder)
  end

  test "success: the folder can be a new one", %{tmp_dir: folder} do
    folder = Path.join(folder, "data")
    assert KeptTexts.stopped(@administrator, folder) == :ok
    refute KeptTexts.kept?(folder)
  end

  # The tests of the app have no Home Assistant either.
  test "success: in the made-up house, nobody keeps a text" do
    refute KeptTexts.kept?()
    assert KeptTexts.stopped(@administrator) == :ok
  end

  test "success: the lines leave each command out of the database of Home Assistant" do
    assert KeptTexts.lines() == """
           recorder:
             exclude:
               event_types:
                 - call_service
           """
  end
end
