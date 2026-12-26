defmodule OracWeb.SignedOut do
  @moduledoc """
  The sign-ins that have ended before their 30 days.

  `Sign out` takes a person out of the cookie of their browser. There can be another copy of that cookie, eg in a backup of the
  computer, and Orac cannot reach that one. So it keeps which sign-ins have ended, and then no cookie of them counts any more.

  Each of them is a small file with the name of the sign-in. In it stands until when its cookies would have counted, in seconds
  since 1970. After that, nobody needs the file.
  """

  require Logger

  alias Orac.PrivateFile

  @doc "Has this sign-in ended? A file that Orac cannot read says so too. `nil` is a browser with no sign-in."
  @spec has?(sign_in :: String.t() | nil) :: boolean()
  def has?(nil), do: false
  def has?(sign_in), do: sign_in |> file() |> File.read() != {:error, :enoent}

  @doc "Keeps that this sign-in has ended. `until` is what `OracWeb.Person.keep/2` has given to its cookie."
  @spec add(sign_in :: String.t(), until :: integer(), now :: integer()) :: :ok
  def add(sign_in, until, now \\ System.os_time(:second)) do
    forget_the_old_ones(now)
    PrivateFile.write!(file(sign_in), Integer.to_string(until))
  rescue
    error in [File.Error, File.RenameError] ->
      Logger.error(
        "Orac cannot write down that somebody has signed out, so another copy of that cookie still counts. #{Exception.message(error)}"
      )
  end

  defp forget_the_old_ones(now) do
    with {:ok, sign_ins} <- File.ls(folder()) do
      for file <- Enum.map(sign_ins, &file/1),
          {:ok, text} <- [File.read(file)],
          {until, ""} <- [Integer.parse(text)],
          now >= until,
          do: File.rm(file)
    end
  end

  defp file(sign_in), do: Path.join(folder(), sign_in)
  defp folder, do: :orac |> Application.fetch_env!(:data) |> Path.join("signed_out")
end
