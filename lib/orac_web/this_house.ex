defmodule OracWeb.ThisHouse do
  @moduledoc """
  Which house this is, for the native app (native/apple). A person can have two houses, each with its own Orac, and the app
  has to tell them apart. So each page says it in its head (`OracWeb.Layouts`), and `OracWeb.AppController.house/2` says it
  with no page.
  """

  alias Orac.House
  alias OracWeb.Endpoint

  @doc "The id stays the same when the house gets another name, or its computer another address."
  @spec about() :: %{id: String.t(), name: String.t()}
  def about, do: %{id: id(Endpoint.config(:secret_key_base)), name: House.name()}

  @doc """
  The id of the Orac that has this key for its cookies (`OracWeb.SigningKey`). Each Orac has its own key, so each has its own id.
  Nobody can find the key from it. The app keeps the id with its widgets and with its trust, so what comes out here never changes.
  """
  @spec id(key :: String.t()) :: String.t()
  def id(key) do
    :hmac
    |> :crypto.mac(:sha256, key, "the id of this house")
    |> binary_part(0, 16)
    |> Base.url_encode64(padding: false)
  end
end
