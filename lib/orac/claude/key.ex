defmodule Orac.Claude.Key do
  @moduledoc """
  The key for the Claude API, from the keychain of this Mac. `priv/claude-key put` puts it there.

  Read it for each request, and keep it nowhere: not in a log and not in the state of a process. So a key that comes
  later works with no new start of the app. With no key the page works as before, and the chat says that it has none.
  """

  @spec read() :: {:ok, String.t()} | {:error, :no_key}
  def read do
    script = Application.app_dir(:orac, "priv/claude-key")

    case System.cmd(script, ["get"], stderr_to_stdout: true) do
      {key, 0} -> {:ok, String.trim(key)}
      {_not_found, _status} -> {:error, :no_key}
    end
  end
end
