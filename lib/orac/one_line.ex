defmodule Orac.OneLine do
  @moduledoc """
  A text of somebody in one line, eg a name or a title.

  What breaks a line is a control character, or one of the two signs that Unicode has for a new line and for a new paragraph.
  """

  @breaks ~r/[\p{Cc}\x{2028}\x{2029}]+/u

  @doc "Whether nothing breaks the line in this text."
  @spec one?(String.t()) :: boolean()
  def one?(text), do: not (text =~ @breaks)

  @doc "The same text with one space where something breaks the line. At its ends, nothing takes the place of that."
  @spec of(String.t()) :: String.t()
  def of(text), do: text |> String.split(@breaks, trim: true) |> Enum.join(" ")
end
