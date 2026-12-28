defmodule Orac.PrivateFile do
  @moduledoc """
  A small file in which Orac keeps something for itself, eg the alarms, the trusted phones, or its login for Home Assistant.
  There can be a secret in it, so only the user of this Orac can read it.

  After a power cut, such a file has its old text or its new one, and never a half of one. When `write!/2` is done, the new
  text is safe. So a person hears "Alarm set" only after that. Each step there has its reason, so keep their order. A text
  that Orac cannot read stays in a second file with the ending `.old`, and the log says so.
  """

  require Logger

  alias Orac.NamesOnDisk

  @doc """
  What this file says, as `read` understands its text. When there is no file yet, it says `nothing`.

  A text that Orac cannot read is not lost, although the next one takes its place. When Orac did not write it, the file gets another
  name, and it says `nothing` too. When only some entries are wrong, the others count, and the whole text goes into a second file.

  The log says so. `words` are for that, eg `{"the alarms", "none is set"}`.
  """
  @spec read(
          Path.t(),
          (String.t() -> {:ok, kept, unread :: non_neg_integer()} | :error),
          nothing :: kept,
          words :: {what :: String.t(), so :: String.t()}
        ) :: kept
        when kept: term()
  def read(file, read, nothing, {what, so}) do
    with {:ok, text} <- File.read(file), {:ok, kept, unread} <- read.(text) do
      if unread > 0,
        do: Logger.error("Orac cannot read #{unread} of #{what}. #{file}: #{copy(file)}")

      kept
    else
      {:error, :enoent} ->
        nothing

      trouble ->
        Logger.error(
          "Orac cannot read #{what}, so #{so}. #{file}: #{why(trouble)}. #{put_aside(file)}"
        )

        nothing
    end
  end

  defp why({:error, reason}), do: :file.format_error(reason)
  defp why(:error), do: "Orac did not write this text"

  @doc "Gives a file that Orac cannot read another name, so that the next one takes nothing away. The sentence is for the log."
  @spec put_aside(Path.t()) :: String.t()
  def put_aside(file) do
    case File.rename(file, file <> ".old") do
      :ok -> "The file is now #{file}.old"
      {:error, reason} -> "It stays where it is: #{:file.format_error(reason)}"
    end
  end

  # The others stay, so the file does too.
  defp copy(file) do
    case File.cp(file, file <> ".old") do
      :ok -> "The whole text is now also in #{file}.old"
      {:error, reason} -> "There is no copy of the text: #{:file.format_error(reason)}"
    end
  end

  @doc """
  The file belongs to its user alone before the secret is in it. It gets its name when it is whole and on the disk, so a
  power cut leaves no empty file. And when this function is done, the name is on the disk too. So after a power cut, the new
  text is there, and not the one of before.
  """
  @spec write!(Path.t(), iodata()) :: :ok
  def write!(file, secret) do
    draft = file <> ".new"
    folder = Path.dirname(file)

    File.mkdir_p!(folder)
    File.write!(draft, "")
    File.chmod!(draft, 0o600)
    File.write!(draft, secret, [:sync])
    File.rename!(draft, file)

    with {:error, reason} <- NamesOnDisk.keep(folder),
         do: raise(File.Error, reason: reason, action: "write to", path: folder)
  end

  @doc """
  Writes the file as `write!/2` does, where Orac goes on without it. When the disk does not take the file, this gives `:error`.
  Then the log has the `sentence`, eg `"Orac cannot write the alarms down."`, with the reason behind it.
  """
  @spec write(Path.t(), iodata(), sentence :: String.t()) :: :ok | :error
  def write(file, secret, sentence) do
    write!(file, secret)
  rescue
    error in [File.Error, File.RenameError] ->
      Logger.error("#{sentence} #{Exception.message(error)}")
      :error
  end
end
