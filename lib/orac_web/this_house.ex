defmodule OracWeb.ThisHouse do
  @moduledoc """
  Which house this is, for the native app (native/apple). A person can have two houses, each with its own Orac, and the
  app has to tell them apart.
  """

  alias Orac.House
  alias OracWeb.Endpoint

  @doc "The id stays the same when the house gets another name, or its computer another address."
  @spec about() :: %{id: String.t(), name: String.t()}
  def about, do: %{id: id(), name: House.name()}

  # Each Orac has its own key for its cookies (OracWeb.SigningKey), so each has its own id. Nobody can find the key from it.
  defp id do
    key = Endpoint.config(:secret_key_base)

    :hmac
    |> :crypto.mac(:sha256, key, "the id of this house")
    |> binary_part(0, 16)
    |> Base.url_encode64(padding: false)
  end
end
