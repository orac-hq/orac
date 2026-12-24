defmodule Orac.SecretFreeFormatter do
  @moduledoc """
  Takes each key for Claude and each token for Home Assistant out of the log.

  It stands around the formatter that the log has already, so it sees each line whole, as the log
  would write it: also the report of a process that crashed with a secret in its hands.
  """

  @doc "Puts this formatter around the one of the log. Call it before anything reads a secret."
  @spec install() :: :ok
  def install do
    {:ok, %{formatter: inner}} = :logger.get_handler_config(:default)
    :ok = :logger.update_handler_config(:default, :formatter, around(inner))
  end

  @spec around({module(), term()}) :: {module(), term()}
  def around({__MODULE__, _inner} = already), do: already
  def around(inner), do: {__MODULE__, inner}

  @doc false
  @spec format(:logger.log_event(), {module(), term()}) :: String.t()
  def format(event, {module, config}) do
    case :unicode.characters_to_binary(module.format(event, config)) do
      text when is_binary(text) -> hide(text)
      {_reason, text, _rest} -> hide(text) <> " (the rest is not text)\n"
    end
  end

  # A token for Home Assistant is a JSON Web Token, and each of those starts with "eyJ". Orac's own login there, and the
  # token of the Supervisor, are long numbers.
  defp hide(text) do
    text
    |> String.replace(~r/sk-ant-[A-Za-z0-9_-]+/, "<key>")
    |> String.replace(~r/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*/, "<token>")
    |> String.replace(~r/[0-9a-f]{100,}/, "<token>")
  end
end
