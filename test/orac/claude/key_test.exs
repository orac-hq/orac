defmodule Orac.Claude.KeyTest do
  # It sets variables of the whole system, so it runs alone.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Orac.TestVariables

  alias Orac.Claude.Key

  # A key that a person has set on this computer counts for no test.
  setup do: set_variables(%{"ORAC_CLAUDE_KEY" => nil})

  describe "on a Mac" do
    @describetag :tmp_dir

    # Only macOS has a keychain.
    @describetag skip: :os.type() != {:unix, :darwin}

    setup %{tmp_dir: folder} do
      keychain = Path.join(folder, "test.keychain-db")
      security(["create-keychain", "-p", "test", keychain])
      on_exit(fn -> security(["delete-keychain", keychain]) end)
      set_variables(%{"CLAUDE_KEYCHAIN" => keychain})
      %{keychain: keychain}
    end

    test "failure: with no entry, there is no key" do
      assert Key.read() == {:error, :no_key}
      refute Key.there?()
      assert check() == {"not there\n", 1}
    end

    test "success: the app finds the key", %{keychain: keychain} do
      store("orac-claude", user(), "sk-ant-made-up", keychain)

      assert Key.read() == {:ok, "sk-ant-made-up"}
      assert Key.there?()
      assert check() == {"there\n", 0}
    end

    # The real `security` would ask the person at this Mac, so another one stands in for it.
    test "failure: when the keychain does not give the key, the log says so", %{tmp_dir: folder} do
      refuses = Path.join(folder, "security")
      File.write!(refuses, "#!/bin/sh\necho 'User canceled the operation.' >&2\nexit 128\n")
      File.chmod!(refuses, 0o700)
      set_variables(%{"PATH" => folder <> ":" <> System.get_env("PATH")})

      log = capture_log(fn -> assert Key.read() == {:error, :no_key} end)
      assert log =~ "The keychain does not give the key for Claude, with the status 128"
    end
  end

  # The first day with Docker or with Home Assistant OS. On a Mac, this test would look into the keychain of a person.
  @tag skip: :os.type() == {:unix, :darwin}
  test "failure: on another computer with nothing set, there is no key" do
    assert Key.read() == {:error, :no_key}
    refute Key.there?()
  end

  defp check, do: System.cmd(Application.app_dir(:orac, "priv/claude-key"), ["check"])

  defp user do
    {name, 0} = System.cmd("id", ["-un"])
    String.trim(name)
  end

  defp store(service, account, secret, keychain) do
    entry = ["-s", service, "-a", account, "-w", secret]
    security(["add-generic-password"] ++ entry ++ [keychain])
  end

  defp security(arguments), do: {_out, 0} = System.cmd("security", arguments)
end
