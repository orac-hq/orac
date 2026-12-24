defmodule Orac.KeychainTest do
  # It sets variables of the whole system, so it runs alone.
  use ExUnit.Case, async: false

  alias Orac.Claude.Key
  alias Orac.HomeAssistant.Token

  @moduletag :tmp_dir

  # Only macOS has a keychain.
  @moduletag skip: :os.type() != {:unix, :darwin}

  setup %{tmp_dir: folder} do
    before = Map.new(["CLAUDE_KEYCHAIN", "TOKEN_KEYCHAIN"], &{&1, System.get_env(&1)})
    keychain = Path.join(folder, "test.keychain-db")
    security(["create-keychain", "-p", "test", keychain])

    on_exit(fn ->
      System.put_env(before)
      security(["delete-keychain", keychain])
    end)

    System.put_env(%{"CLAUDE_KEYCHAIN" => keychain, "TOKEN_KEYCHAIN" => keychain})
    %{keychain: keychain}
  end

  test "failure: with no entry, there is no key and no token" do
    assert Key.read() == {:error, :no_key}
    assert Token.read() == {:error, :no_token}
    assert check("claude") == {"not there\n", 1}
  end

  test "success: the key and the token stand side by side", %{keychain: keychain} do
    store("orac-claude", user(), "sk-ant-made-up", keychain)
    store("orac-home-assistant", "home-assistant", "eyJmade.up.token", keychain)

    assert Key.read() == {:ok, "sk-ant-made-up"}
    assert Token.read() == {:ok, "eyJmade.up.token"}
    assert check("claude") == {"there\n", 0}
  end

  test "invariant: the keychain of another Home Assistant does not move the key", context do
    store("orac-claude", user(), "sk-ant-made-up", context.keychain)
    System.put_env("TOKEN_KEYCHAIN", Path.join(context.tmp_dir, "no-such.keychain-db"))

    assert Key.read() == {:ok, "sk-ant-made-up"}
  end

  defp check(name) do
    System.cmd(Application.app_dir(:orac, "priv/token"), ["check", name])
  end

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
