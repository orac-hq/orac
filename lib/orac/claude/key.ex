defmodule Orac.Claude.Key do
  @moduledoc """
  The key for the Claude API. `Orac.Keychain` says where it is and how to treat it.

  With no key the page works as before, and the chat says that it has no key. Read the key for each
  request, so a key that comes later works with no new start of the app.
  """

  alias Orac.Keychain

  @spec read() :: {:ok, String.t()} | {:error, :no_key}
  def read do
    with :error <- Keychain.read(:claude), do: {:error, :no_key}
  end
end
