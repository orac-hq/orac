defmodule OracWeb.SigningKeyTest do
  use ExUnit.Case, async: true

  import Bitwise

  alias OracWeb.SigningKey

  @moduletag :tmp_dir

  test "success: the first start makes a key, and each later one reads it", %{tmp_dir: folder} do
    folder = Path.join(folder, "not there yet")
    key = SigningKey.read!(folder)

    # Phoenix takes no shorter one.
    assert byte_size(key) >= 64
    assert SigningKey.read!(folder) == key
  end

  test "invariant: only its user can read the file", %{tmp_dir: folder} do
    SigningKey.read!(folder)

    assert [file] = File.ls!(folder)
    assert %{mode: mode} = folder |> Path.join(file) |> File.stat!()
    assert (mode &&& 0o777) == 0o600
  end

  test "invariant: no two houses have the same key", %{tmp_dir: folder} do
    refute SigningKey.read!(Path.join(folder, "one")) ==
             SigningKey.read!(Path.join(folder, "two"))
  end

  test "failure: a file that nobody can read stops the start", %{tmp_dir: folder} do
    SigningKey.read!(folder)
    [file] = File.ls!(folder)
    folder |> Path.join(file) |> File.rm!()
    folder |> Path.join(file) |> File.mkdir!()

    assert_raise File.Error, fn -> SigningKey.read!(folder) end
  end
end
