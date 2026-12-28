defmodule OracWeb.SigningKey do
  @moduledoc """
  The key that signs the cookie of a browser and the link of an open page.

  Whoever knows this key can sign something that Orac then takes for its own. So the repo has none. Each Orac makes its key at
  the first start, and keeps it in a file that only its user can read.

  When that file is gone, Orac makes a new one, and each open page loads once more. A new key does two more things. Nobody is
  signed in any more, because each cookie has the old signature. And the native app takes this Orac for a new house, because
  the id of a house comes from its key (`OracWeb.ThisHouse`). So a person has to trust each phone again, and to set again each
  key that stands outside the pages, eg on the Home Screen.
  """

  alias Orac.PrivateFile

  @doc "The key in this folder. With none there, it makes one."
  @spec read!(Path.t()) :: String.t()
  def read!(folder) do
    file = Path.join(folder, "signing_key")

    case File.read(file) do
      {:ok, key} -> key
      {:error, :enoent} -> make!(file)
      {:error, reason} -> raise File.Error, reason: reason, action: "read file", path: file
    end
  end

  defp make!(file) do
    key = 64 |> :crypto.strong_rand_bytes() |> Base.encode64()
    PrivateFile.write!(file, key)
    key
  end
end
