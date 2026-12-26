defmodule OracWeb.OpenFile do
  @moduledoc """
  The file that a person has open on the page Files: its text on the disk, what is in the field of the page, and what Orac says
  of that. A new file has no text on the disk yet. It starts with one from `Orac.Editor.example/1`, and a camera has its name too.

  - `what`: the path of the file. For a new one it is as `Orac.Editor` has it, with the name that a person has typed so far.
  - `path`: the same path. A new panel has the one that it gets, and any other new file has none before a person saves it.
  - `field`: the address of the page when the file opened. The field of the page has its id from that. So it stays when a new
    file gets its path, and a person can go on typing.
  - `saved` and `mark`: the file as `Orac.Editor.read/1` gives it. Without a mark, nobody can change it. A new file has the text
    that it started with, and no mark.
  - `name_at_start`: the name that a new file started with. It is `""` for a group and an activity, and `nil` where nobody is
    asked for a name.
  - `put`: what Orac itself has put into the field last.
  - `by_orac`: the lines there that Orac has written, by their number in `put`.
  - `text`: what is in the field now.
  - `check`: what Orac said last, as `Orac.Editor.check/5` gives it, with the `text` that it was about.
  - `name_trouble`: why a new file cannot have the name that the person has typed, or `nil`.
  """

  alias Orac.Editor
  alias Orac.Files.{Folder, Overview, Text}

  @enforce_keys [:what, :path, :field, :saved, :mark, :put, :text, :check]
  defstruct [
    :what,
    :path,
    :field,
    :saved,
    :mark,
    :put,
    :text,
    :check,
    :name_at_start,
    :name_trouble,
    by_orac: []
  ]

  @type t :: %__MODULE__{
          what: (path :: String.t()) | Editor.new(),
          path: String.t() | nil,
          field: String.t(),
          saved: String.t(),
          mark: Folder.mark() | nil,
          name_at_start: String.t() | nil,
          put: String.t(),
          by_orac: [pos_integer()],
          text: String.t(),
          check: %{
            text: String.t(),
            mistakes: [Overview.mistake()],
            others: [Overview.mistake()],
            rooms: [Orac.House.Room.t()],
            shows: Orac.House.Preview.shown() | nil
          },
          name_trouble: Editor.trouble() | nil
        }

  @doc "A file as it is on the disk. Its mistakes are there from the start, and the rest comes with the first check."
  @spec new(Editor.file(), [Overview.mistake()]) :: t()
  def new(%{path: path, text: text, mark: mark}, mistakes),
    do: with_text(text, what: path, path: path, field: path, mark: mark, mistakes: mistakes)

  @doc "A file that is not there yet, with the text that it starts with. `path` and `field` are as above."
  @spec start(Editor.new(), path :: String.t() | nil, field :: String.t(), text :: String.t()) ::
          t()
  def start(what, path, field, text) do
    open = with_text(text, what: what, path: path, field: field, mark: nil, mistakes: [])
    %{open | name_at_start: name(open)}
  end

  defp with_text(text, file) do
    {mistakes, file} = Keyword.pop!(file, :mistakes)
    check = %{text: text, mistakes: mistakes, others: [], rooms: [], shows: nil}
    struct!(__MODULE__, [saved: text, put: text, text: text, check: check] ++ file)
  end

  @doc "Whether the file is not on the disk yet."
  @spec new?(t()) :: boolean()
  def new?(%{what: what}), do: is_tuple(what)

  @doc "Whether a person can change it at all."
  @spec changes?(t()) :: boolean()
  def changes?(%{mark: mark} = open), do: new?(open) or mark != nil

  @doc "What the page and the browser call this file: its path, or for a new one the address of its page."
  @spec id(t()) :: String.t()
  def id(%{field: field} = open), do: if(new?(open), do: field, else: open.path)

  @doc "The name of a new group, a new activity or a new camera, or `nil`. No other file asks for one."
  @spec name(t()) :: String.t() | nil
  def name(%{what: {_kind, _place, name}}), do: name
  def name(_file_or_panel), do: nil

  @doc "The same after a person has typed. `name` counts only for a file that asks for one."
  @spec type(t(), text :: String.t(), name :: String.t() | nil) :: t()
  def type(open, text, name \\ nil)

  def type(%{what: {kind, place, _older}} = open, text, name) when is_binary(name),
    do: %{open | text: text, what: {kind, place, name}}

  def type(open, text, _name), do: %{open | text: text}

  @doc "Puts another text into the field, eg with a line that Orac has written. Only a person saves it."
  @spec put(t(), text :: String.t()) :: t()
  def put(%{text: before} = open, text) do
    {start, ending, _before, count} = same_lines(before, text)
    older = for line <- written(open), now = moved(line, before, text), do: now
    by_orac = older ++ Enum.to_list((start + 1)..(count - ending)//1)
    %{open | put: text, text: text, by_orac: by_orac}
  end

  @doc "Puts the text of the disk into the field again, or that of the start, with the name that it had there."
  @spec put_back(t()) :: t()
  def put_back(%{saved: saved, name_at_start: name} = open),
    do: type(%{open | put: saved, by_orac: [], name_trouble: nil}, saved, name)

  @doc "The same after a save. A person can have typed more by now. A new file has its path then."
  @spec saved(t(), Editor.file()) :: t()
  def saved(%{what: what} = open, %{path: path, text: text, mark: mark}) when is_tuple(what) do
    file = %{what: path, path: path, saved: text, mark: mark, put: text, text: text}
    Map.merge(open, Map.merge(file, %{name_at_start: nil, name_trouble: nil}))
  end

  def saved(open, %{text: text, mark: mark}),
    do: %{open | saved: text, mark: mark, put: text, by_orac: []}

  @doc """
  What Orac looks at: this file, with a name for a new one that has none yet. `checked/3` knows it by that.
  """
  @spec to_check(t(), name :: String.t()) :: (path :: String.t()) | Editor.new()
  def to_check(%{what: {kind, place, ""}}, name), do: {kind, place, name}
  def to_check(%{what: what}, _name), do: what

  @doc """
  The same after Orac has looked at `asked`, the file with its text. A person can have typed more by now, and then nothing
  changes.
  """
  @spec checked(t(), asked :: t(), {:ok, Editor.check()} | {:error, Editor.trouble()}) :: t()
  def checked(%{what: what, text: text} = open, %{what: what, text: text}, answer),
    do: hear(open, answer)

  def checked(open, _older, _answer), do: open

  defp hear(%{text: text} = open, {:ok, check}),
    do: %{open | check: Map.put(check, :text, text), name_trouble: nil}

  # Without a name there is nothing wrong with it yet. For a panel, the save says that somebody else was faster.
  defp hear(open, {:error, trouble}),
    do: if(name(open) in [nil, ""], do: open, else: %{open | name_trouble: trouble})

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
  @spec come_back(t(), text :: String.t(), mark :: String.t(), name :: String.t() | nil) :: t()
  def come_back(open, text, mark, name \\ nil)

  def come_back(%{what: what} = open, text, _mark, name) when is_tuple(what),
    do: type(open, text, name)

  def come_back(%{mark: nil} = open, _text, _mark, _name), do: open

  def come_back(%{saved: saved} = open, text, mark, _name) do
    if same?(text, saved) or Folder.mark(like(text, saved)) == mark,
      do: open,
      else: %{type(open, text) | mark: mark}
  end

  @doc "Whether a person would lose something that is not on the disk. A new file has nothing of theirs at its start."
  @spec unsaved?(t()) :: boolean()
  def unsaved?(%{saved: saved, text: text, name_at_start: name} = open),
    do: changes?(open) and (name(open) != name or not same?(text, saved))

  @doc "Whether there is something to save. A camera has a name from its start, so a person can save it as it is."
  @spec to_save?(t()) :: boolean()
  def to_save?(open), do: unsaved?(open) or name(open) not in [nil, ""]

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
  def written(%{put: put, by_orac: by_orac, text: text}),
    do: for(line <- by_orac, now = moved(line, put, text), do: now)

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
