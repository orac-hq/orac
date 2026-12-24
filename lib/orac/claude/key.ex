defmodule Orac.Claude.Key do
  @moduledoc """
  The key for the Claude API.

  It is in the settings of Orac (`Orac.Claude.Settings`). On a Mac, it can be in the keychain in their place.
  `priv/claude-key put` puts it there.

  Read it for each request, and keep it nowhere: not in a log and not in the state of a process. So a key that comes
  later works with no new start of the app. With no key the page works as before, and the chat says that it has none.
  """

  alias Orac.Claude.Settings

  @spec read() :: {:ok, String.t()} | {:error, :no_key}
  def read do
    with :error <- Settings.key(), do: from_keychain(:os.type())
  end

  defp from_keychain({:unix, :darwin}) do
    script = Application.app_dir(:orac, "priv/claude-key")

    case System.cmd(script, ["get"], stderr_to_stdout: true) do
      {key, 0} -> {:ok, String.trim(key)}
      {_not_found, _status} -> {:error, :no_key}
    end
  end

  defp from_keychain(_another_system), do: {:error, :no_key}
end
