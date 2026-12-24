defmodule Orac.HomeAssistant.Token do
  @moduledoc """
  The access token for Home Assistant. `Orac.Keychain` says where it is and how to treat it.
  """

  alias Orac.Keychain

  @spec read() :: {:ok, String.t()} | {:error, :no_token}
  def read do
    with :error <- Keychain.read(:home_assistant), do: {:error, :no_token}
  end
end
