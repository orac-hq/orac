defmodule Orac.Claude.Key do
  @moduledoc """
  The key for the Claude API.

  It is in the settings of Orac (`Orac.Claude.Settings`). On a Mac, it can be in the keychain in their place.
  `priv/claude-key put` puts it there.

  Read it for each request, and keep it nowhere: not in a log and not in the state of a process. So a key that comes
  later works with no new start of the app. With no key, no page has a button for the chat, and a person who speaks hears that
  Claude is not set up yet.
  """

  require Logger

  alias Orac.Claude.Settings

  # With this status, `security` of the Mac says that the keychain has no such entry.
  @no_entry 44

  @doc "The key. While Home Assistant does not give the settings, nobody knows if there is one, so it says `:busy`."
  @spec read() :: {:ok, String.t()} | {:error, :no_key | :busy}
  def read do
    case Settings.look_up_key() do
      {:ok, key} -> {:ok, key}
      :not_set -> from_keychain(:os.type())
      :not_known -> {:error, :busy}
    end
  end

  @doc """
  Whether Orac has a key. While Home Assistant does not give the settings, nobody knows that. Then it says yes, because a page
  asks only once, and the settings are away only for a moment.
  """
  @spec there?() :: boolean()
  def there? do
    case Settings.look_up_key() do
      :not_set -> in_keychain?(:os.type())
      _a_key_or_not_known -> true
    end
  end

  # This one does not give the key.
  defp in_keychain?({:unix, :darwin}), do: match?({_says, 0}, keychain("check"))
  defp in_keychain?(_another_system), do: false

  defp from_keychain({:unix, :darwin}) do
    case keychain("get") do
      {key, 0} ->
        {:ok, String.trim(key)}

      {_says, @no_entry} ->
        {:error, :no_key}

      {_says, status} ->
        Logger.warning("The keychain does not give the key for Claude, with the status #{status}")
        {:error, :no_key}
    end
  end

  defp from_keychain(_another_system), do: {:error, :no_key}

  defp keychain(command) do
    script = Application.app_dir(:orac, "priv/claude-key")
    System.cmd(script, [command], stderr_to_stdout: true)
  end
end
