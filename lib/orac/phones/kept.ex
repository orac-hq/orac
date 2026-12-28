defmodule Orac.Phones.Kept do
  @moduledoc """
  The phones that the house trusts, as they stand in their file. `Orac.Phones.Server` writes the whole text after each change,
  and reads it once, when it starts.

  The key of a phone is there only as its public half, so the file has no secret. An entry that Orac cannot read takes away
  only itself. That phone then has to be trusted again, and the others notice nothing.
  """

  alias Orac.Phones.Signed

  @type phone :: %{id: String.t(), name: String.t(), key: Signed.key(), came: DateTime.t()}

  @doc "The text for the file."
  @spec text([phone()]) :: String.t()
  def text(phones) do
    phones = for phone <- phones, do: %{phone | key: Base.encode64(phone.key)}
    Jason.encode!(%{phones: phones})
  end

  @doc """
  What the text of a file says, and how many of its phones Orac cannot read. A text with no phones at all is an `:error`, because Orac did
  not write it.
  """
  @spec read(text :: String.t()) :: {:ok, [phone()], unread :: non_neg_integer()} | :error
  def read(text) do
    case Jason.decode(text) do
      {:ok, %{"phones" => entries}} when is_list(entries) ->
        phones = for entry <- entries, {:ok, phone} <- [phone(entry)], do: phone
        {:ok, phones, length(entries) - length(phones)}

      _another_text ->
        :error
    end
  end

  defp phone(%{"id" => "" <> id, "name" => "" <> name, "key" => key, "came" => "" <> came}) do
    with {:ok, key} <- Signed.key(key),
         {:ok, came, _offset} <- DateTime.from_iso8601(came),
         do: {:ok, %{id: id, name: name, key: key, came: came}}
  end

  defp phone(_no_phone), do: :error
end
