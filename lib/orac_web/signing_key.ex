defmodule OracWeb.SigningKey do
  @moduledoc """
  The key that signs the cookie of a browser and the link of an open page.

  Whoever knows this key can sign something that the app then takes for its own. So the repo has none. Each Orac makes
  its key at the first start, and keeps it in a file that only its user can read. When that file is gone, Orac makes a
  new one, and each open page loads once more.
  """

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

  # The file belongs to its user alone before the key is in it. It gets its name when it is whole.
  defp make!(file) do
    key = 64 |> :crypto.strong_rand_bytes() |> Base.encode64()
    draft = file <> ".new"

    File.mkdir_p!(Path.dirname(file))
    File.write!(draft, "")
    File.chmod!(draft, 0o600)
    File.write!(draft, key)
    File.rename!(draft, file)
    key
  end
end
