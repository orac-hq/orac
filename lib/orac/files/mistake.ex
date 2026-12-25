defmodule Orac.Files.Mistake do
  @moduledoc """
  One thing that is wrong in the files of a house, for the person who can put it right.

  - `location`: the folder of the house, eg `"home"`, or `nil` for a file that is in none, eg one of `meta/types`.
  - `file`: the file in that folder, eg `"living-room/lamp.device"`.
  - `line`: the number of the line, or `nil` when it is about the whole file.
  - `text`: what is wrong, and what to write.
  - `fix`: the whole right line, or `nil` when only the person knows what it should say.
  """

  @enforce_keys [:location, :file, :line, :text]
  defstruct [:location, :file, :line, :text, :fix]

  @type t :: %__MODULE__{
          location: String.t() | nil,
          file: String.t(),
          line: pos_integer() | nil,
          text: String.t(),
          fix: String.t() | nil
        }

  @doc "The path of the file that it is about, or that of any other thing with these two parts, eg of an `Orac.Files.Source`."
  @spec path(%{
          :location => String.t() | nil,
          :file => String.t(),
          optional(atom()) => term()
        }) :: String.t()
  def path(%{location: nil, file: file}), do: file
  def path(%{location: location, file: file}), do: location <> "/" <> file

  @doc "The whole message, eg `\"living-room/lamp.device, line 2: put a space after the colon, like this: type: light\"`."
  @spec message(t()) :: String.t()
  def message(%{line: nil} = mistake), do: "#{mistake.file}: #{mistake.text}"
  def message(mistake), do: "#{mistake.file}, line #{mistake.line}: #{mistake.text}"
end
