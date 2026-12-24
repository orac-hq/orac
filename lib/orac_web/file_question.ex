defmodule OracWeb.FileQuestion do
  @moduledoc "The questions of the page Files. Nothing changes before the answer."

  alias OracWeb.{FileOwner, Question}

  @typedoc """
  - `:delete`: whether the file goes away.
  - `{:leave, way}`: whether Orac saves the text of a person who is on their way to another page.
  - `:changed`: which text counts, because somebody else has changed the file.
  """
  @type about :: :delete | {:leave, way :: term()} | :changed

  @doc """
  The question before a file goes away. The panel of a group or of an activity goes along, so the question names it too.
  `comes_back?` is as `Orac.Editor.comes_back?/1` says.
  """
  @spec delete(FileOwner.t(), path :: String.t(), comes_back? :: boolean()) :: Question.t()
  def delete(owner, path, comes_back?) do
    names = for file <- goes(owner, path), do: Path.basename(file)

    %Question{
      about: :delete,
      text: "Delete #{Enum.join(names, " and ")}?",
      says: after_it(Path.extname(path), comes_back?),
      answers: {"No, keep it", "Yes, delete it"}
    }
  end

  defp goes(%{kind: kind, files: [path | _panel] = files}, path) when kind in [:group, :activity],
    do: files

  defp goes(_owner, path), do: [path]

  defp after_it(".orac", _comes_back?), do: "The standard panel then comes back."
  defp after_it(_another_file, true), do: "Orac then makes a new one."
  defp after_it(_another_file, false), do: nil

  @doc "The question to a person who leaves a text that nobody has saved."
  @spec leave(path :: String.t(), way :: term()) :: Question.t()
  def leave(path, way),
    do: %Question{
      about: {:leave, way},
      text: "Save #{Path.basename(path)}?",
      answers: {"No", "Save"}
    }

  @doc "The question after a save that came too late."
  @spec changed() :: Question.t()
  def changed do
    %Question{
      about: :changed,
      text: "Somebody else has changed this file.",
      answers: {"Take the new one", "Write over it"}
    }
  end
end
