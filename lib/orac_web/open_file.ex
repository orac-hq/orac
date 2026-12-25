defmodule OracWeb.OpenFile do
  @moduledoc """
  The file that a person has open on the page Files: its text on the disk, what is in the field of the page, and what Orac says
  of that.

  - `path`, `saved` and `mark`: the file as `Orac.Editor.read/1` gives it. Without a mark, nobody can change it.
  - `put`: what Orac itself has put into the field last.
  - `new`: the lines there that Orac has written, by their number in `put`.
  - `text`: what is in the field now.
  - `check`: what Orac said last, as `Orac.Editor.check/5` gives it, with the `text` that it was about.
  """

  alias Orac.Editor
  alias Orac.Files.{Folder, Overview, Text}

  @enforce_keys [:path, :saved, :mark, :put, :text, :check]
  defstruct [:path, :saved, :mark, :put, :text, :check, new: []]

  @type t :: %__MODULE__{
          path: String.t(),
          saved: String.t(),
          mark: Folder.mark() | nil,
          put: String.t(),
          new: [pos_integer()],
          text: String.t(),
          check: %{
            text: String.t(),
            mistakes: [Overview.mistake()],
            others: [Overview.mistake()],
            rooms: [Orac.House.Room.t()],
            shows: Orac.House.Preview.shown() | nil
          }
        }

  @doc "A file as it is on the disk. Its mistakes are there from the start, and the rest comes with the first check."
  @spec new(Editor.file(), [Overview.mistake()]) :: t()
  def new(%{path: path, text: text, mark: mark}, mistakes) do
    check = %{text: text, mistakes: mistakes, others: [], rooms: [], shows: nil}
    %__MODULE__{path: path, saved: text, mark: mark, put: text, text: text, check: check}
  end

  @doc "The same after a person has typed."
  @spec type(t(), text :: String.t()) :: t()
  def type(open, text), do: %{open | text: text}

  @doc "Puts another text into the field, eg with a line that Orac has written. Only a person saves it."
  @spec put(t(), text :: String.t()) :: t()
  def put(%{text: before} = open, text) do
    {start, ending, _before, count} = same_lines(before, text)
    older = for line <- written(open), now = moved(line, before, text), do: now
    %{open | put: text, text: text, new: older ++ Enum.to_list((start + 1)..(count - ending)//1)}
  end

  @doc "Puts the text of the disk into the field again."
  @spec put_back(t()) :: t()
  def put_back(%{saved: saved} = open), do: %{open | put: saved, text: saved, new: []}

  @doc "The same after a save. A person can have typed more by now."
  @spec saved(t(), Editor.file()) :: t()
  def saved(open, %{text: text, mark: mark}),
    do: %{open | saved: text, mark: mark, put: text, new: []}

  @doc "The same after Orac has looked at this text. A person can have typed more by now, and then nothing changes."
  @spec checked(t(), text :: String.t(), Editor.check()) :: t()
  def checked(%{text: text} = open, text, check), do: %{open | check: Map.put(check, :text, text)}
  def checked(open, _older_text, _check), do: open

  @doc """
  Puts one line right, as the check has it. `line` and `fix` say which mistake a person means. Nothing changes when they are of
  an older check, or when the person has changed the line since then.
  """
  @spec fix(t(), line :: pos_integer(), fix :: String.t()) :: t()
  def fix(%{text: text, check: %{mistakes: mistakes}} = open, line, fix) do
    with true <- Enum.any?(mistakes, &(&1.line == line and &1.fix == fix)),
         now when now != nil <- now(open, line) do
      put(open, Text.with_line(text, now, fix))
    else
      _nothing_to_fix -> open
    end
  end

  @doc """
  What is in the field of a page that comes back, eg after the link was lost. `mark` is the one that the field had then.

  Somebody can have changed the file meanwhile. If the person had typed nothing, the file is as it is on the disk now. Else it
  keeps the mark of the field. So nobody writes over the other text without a question.
  """
  @spec come_back(t(), text :: String.t(), mark :: String.t()) :: t()
  def come_back(%{mark: nil} = open, _text, _mark), do: open

  def come_back(%{saved: saved} = open, text, mark) do
    if same?(text, saved) or Folder.mark(like(text, saved)) == mark,
      do: open,
      else: %{type(open, text) | mark: mark}
  end

  @doc "Whether the field has something that is not on the disk."
  @spec unsaved?(t()) :: boolean()
  def unsaved?(%{mark: nil}), do: false
  def unsaved?(%{saved: saved, text: text}), do: not same?(text, saved)

  @doc "Whether two texts say the same. A browser gives other ends of the lines than the disk has."
  @spec same?(String.t(), String.t()) :: boolean()
  def same?(text, other), do: like(text, other) == other

  defp like(text, other), do: Text.with_ends_of(text, other)

  @doc """
  Where a line of the last check is in the field now, or `nil`. A line that the person has changed since then is nowhere, because
  nobody has looked at it yet.
  """
  @spec now(t(), line :: pos_integer()) :: pos_integer() | nil
  def now(%{check: %{text: checked}, text: text}, line), do: moved(line, checked, text)

  @doc "The lines in the field that Orac has written, and that the person has left as they are."
  @spec written(t()) :: [pos_integer()]
  def written(%{put: put, new: new, text: text}),
    do: for(line <- new, now = moved(line, put, text), do: now)

  @doc """
  Whether the last words in the field are from Orac, as after `Show it`. So what is new comes last in the picture of a room too.
  """
  @spec ends_with_new?(t()) :: boolean()
  def ends_with_new?(%{text: text} = open) do
    with_words = for {line, number} <- Text.lines(text), String.trim(line) != "", do: number
    List.last(with_words) in written(open)
  end

  defp moved(line, from, to) do
    {start, ending, before, count} = same_lines(from, to)

    cond do
      line <= start -> line
      line > before - ending -> line + count - before
      true -> nil
    end
  end

  # How many lines are the same at the start of both texts and at their end, and how many each one has.
  defp same_lines(from, to) do
    [from, to] = for text <- [from, to], do: for({line, _number} <- Text.lines(text), do: line)
    [before, count] = [length(from), length(to)]
    start = alike(from, to)
    ending = alike(Enum.reverse(from), Enum.reverse(to))
    {start, min(ending, min(before, count) - start), before, count}
  end

  defp alike(from, to),
    do: from |> Enum.zip(to) |> Enum.take_while(fn {one, other} -> one == other end) |> length()
end
