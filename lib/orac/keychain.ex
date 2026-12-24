defmodule Orac.Keychain do
  @moduledoc """
  The app's secrets, from the keychain of this machine.

  `priv/token put` puts them there. Read one at the moment of use, and keep it nowhere: not in a log
  and not in the state of a process.
  """

  @type name :: :home_assistant | :claude

  @spec read(name()) :: {:ok, String.t()} | :error
  def read(name) do
    script = Application.app_dir(:orac, "priv/token")

    case System.cmd(script, ["get", entry(name)], stderr_to_stdout: true) do
      {secret, 0} -> {:ok, String.trim(secret)}
      {_not_found, _status} -> :error
    end
  end

  defp entry(:home_assistant), do: "home-assistant"
  defp entry(:claude), do: "claude"
end
