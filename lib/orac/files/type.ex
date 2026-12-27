defmodule Orac.Files.Type do
  @moduledoc """
  What a type of thing can do, eg `light` or `samsung-tv`.

  The first types say what such a thing can do, eg `can: power, brightness`. Every other type builds on one of them, and
  its lines change that: they add keys, leave some out, or say when the thing goes off. The file of a device does the
  same to its type. So a device has a type of its own here, which nobody else has.

  A key has the command for the device itself, or the one for its hub, or both. With neither, Home Assistant has an
  action for it, eg for the Off of a light.
  """

  alias Orac.Files.{Fields, Fix, Panel, Word}
  alias Orac.House
  alias Orac.House.Key

  @enforce_keys [:id, :is, :can, :blocks, :keys]
  defstruct [
    :id,
    :is,
    :can,
    :blocks,
    :keys,
    left_out: [],
    fits: [],
    ask: [],
    never_asks?: false,
    off_after: nil,
    wakes_by: nil,
    connect_first?: false,
    more_wakes: 0,
    keys_at_once?: false,
    hold: nil
  ]

  @typedoc """
  A key of a thing. The first of its words is the one that a person sees, and the others work in the files too. A key
  that `Orac.House.Key` does not have has its first word as its name.
  """
  @type key :: %{
          key: Key.t() | String.t(),
          words: [String.t()],
          input?: boolean(),
          command: String.t() | nil,
          by_hub: String.t() | nil
        }

  @typedoc """
  A type. `is` has its id and those of all the types that it builds on, eg `["samsung-tv", "tv"]`. `ask` has the keys that
  show a question first. `never_asks?` is for `ask: no`, which also takes away the questions of a type below, and the one that
  a voice gets before a plug goes off (`Orac.House.OnOff`). `off_after` and `hold` are in seconds. The others are the lines
  with the same names, as `Orac.Files.Fields` says.
  """
  @type t :: %__MODULE__{
          id: String.t(),
          is: [String.t()],
          can: [String.t()],
          blocks: [atom()],
          keys: [key()],
          left_out: [atom() | String.t()],
          fits: [String.t()],
          ask: [Key.t() | String.t()],
          never_asks?: boolean(),
          off_after: pos_integer() | nil,
          wakes_by: Key.t() | String.t() | nil,
          connect_first?: boolean(),
          more_wakes: non_neg_integer(),
          keys_at_once?: boolean(),
          hold: float() | nil
        }

  # The kinds of a thing that shows or plays something. On a screen, they come last (`Orac.Files.Place`).
  @plays ~w(tv player speaker)

  @doc "Whether a thing with these types in its `is` shows or plays something."
  @spec plays?(is :: [String.t()]) :: boolean()
  def plays?(is), do: Enum.any?(@plays, &(&1 in is))

  @doc "Whether the things of this integration of Home Assistant get the type by themselves."
  @spec fits?(t(), integration :: String.t() | nil) :: boolean()
  def fits?(_type, nil), do: false

  def fits?(type, integration),
    do: Enum.any?(type.fits, &(Word.slug(&1) == Word.slug(integration)))

  # What each word after `can` stands for: a block of the panel, the keys that Home Assistant has an action for, and the keys
  # that need a command. A block for a level says itself which keys it has. A picture has no key.
  @can %{
    "power" => {nil, [:power_on, :power_off], [:power, :sleep]},
    "keys" =>
      {:remote, [],
       ~w(up down left right ok back home menu info exit play pause play_pause stop rewind fast_forward skip_back
          skip_forward subtitles)a},
    "channels" =>
      {nil, [],
       ~w(guide list channel_up channel_down last_channel record red green yellow blue digit_0 digit_1 digit_2
          digit_3 digit_4 digit_5 digit_6 digit_7 digit_8 digit_9)a},
    "inputs" => {:inputs, [], Key.inputs()},
    "play" => {nil, Key.playing(), []},
    "volume" => {:volume, [:volume_up, :volume_down], []},
    "mute" => {nil, [:mute], []},
    "brightness" => {:brightness, House.Panel.keys(:brightness), []},
    "warmth" => {:colours, [:colour_warm, :colour_white, :colour_cold], []},
    "colour" =>
      {:colours,
       ~w(colour_red colour_orange colour_yellow colour_green colour_blue colour_purple)a, []},
    "speed" => {:speed, House.Panel.keys(:speed), []},
    "temperature" => {:temperature, House.Panel.keys(:temperature), []},
    "modes" => {:modes, [], []},
    "picture" => {nil, [], []},
    "position" => {:position, House.Panel.keys(:position), []}
  }

  # The lines with one value that a type takes as it is.
  @values [
    off_after: :off_after,
    connect_first: :connect_first?,
    more_wakes: :more_wakes,
    keys_at_once: :keys_at_once?,
    hold: :hold
  ]

  # The word of each key of Orac, and each key by its name in the code.
  @words Map.new(Key.all(), &{&1, Word.plain(Key.label(&1))})
  @names Map.new(Key.all(), &{Atom.to_string(&1), &1})

  @doc "Each word that can stand after `can`."
  @spec abilities() :: [String.t()]
  def abilities, do: Map.keys(@can)

  @doc "A type that builds on no other one. It can do nothing yet."
  @spec new(String.t()) :: t()
  def new(id), do: %__MODULE__{id: id, is: [id], can: [], blocks: [], keys: []}

  @doc "The type with these words after `can` too, or what is wrong with them."
  @spec able(t(), [Fields.value()]) :: {:ok, t()} | {:error, [Fields.wrong()]}
  def able(type, can) do
    case for {word, line} <- can, not is_map_key(@can, Word.plain(word)), do: {word, line} do
      [] ->
        can = for {word, _line} <- can, do: Word.plain(word)
        blocks = for word <- can, {block, _actions, _keys} = @can[word], block != nil, do: block
        actions = for word <- can, {_block, actions, _keys} = @can[word], key <- actions, do: key
        there = for %{key: key} <- type.keys, do: key

        {:ok,
         %{
           type
           | can: Enum.uniq(type.can ++ can),
             blocks: Enum.uniq(type.blocks ++ blocks),
             keys: type.keys ++ Enum.map(Enum.uniq(actions) -- there, &named/1),
             left_out: Enum.reject(type.left_out, &(&1 in keys_of(can)))
         }}

      wrong ->
        {:error, for({word, line} <- wrong, do: {line, cannot(Word.plain(word), word)})}
    end
  end

  # A person can look for this word, because a text goes to these two from the page.
  defp cannot("text", _word),
    do: "take the word text out, because a roku and an apple-tv take a text by themselves"

  defp cannot(_plain, word), do: Fix.near("nothing can #{word}", word, abilities())

  @doc "Every key that a thing with these words after `can` can have."
  @spec keys_of([String.t()]) :: [Key.t()]
  def keys_of(can) do
    for word <- can, {_block, actions, keys} = @can[word], key <- actions ++ keys, do: key
  end

  defp named(key),
    do: %{
      key: key,
      words: [Key.label(key)],
      input?: key in Key.inputs(),
      command: nil,
      by_hub: nil
    }

  @doc """
  The type with the keys that a hub has for such a thing, and the time for which the hub holds each one. `hub` is the type
  of the hub.

  With an entity of its own, the thing keeps its own way too. With none, a key works only through the hub. What `play` adds
  to a type goes only to a player in Home Assistant. So a speaker behind a hub has none of these keys from the hub.
  """
  @spec through_hub(t(), hub :: t(), entity? :: boolean()) :: t()
  def through_hub(type, hub, entity?) do
    own = if entity?, do: type.keys, else: []
    allowed = keys_of(type.can -- ["play"]) -- type.left_out

    keys =
      for %{key: key, command: command} <- hub.keys,
          command != nil,
          key in allowed,
          reduce: own do
        keys -> put(keys, key, :by_hub, command)
      end

    commands_first(%{type | keys: keys, hold: hub.hold})
  end

  @doc """
  Whether the thing gets its commands by a `remote` of Home Assistant. An LG TV has none there, and its player takes them.
  """
  @spec remote?(t()) :: boolean()
  def remote?(%{is: is, keys: keys}),
    do: "lg-tv" not in is and Enum.any?(keys, &(&1.command != nil))

  # Home Assistant has an action for each key of `play`. The commands of a file and of a hub come first. So a thing with a
  # remote has only its own ones, and the one key for Play and Pause goes the same way as these two.
  defp commands_first(type) do
    cond do
      remote?(type) -> only_commands(type, Key.playing())
      Enum.any?([:play, :pause], &command?(type, &1)) -> only_commands(type, [:play_pause])
      true -> type
    end
  end

  defp only_commands(type, keys),
    do: %{type | keys: Enum.reject(type.keys, &(&1.key in keys and not command?(type, &1.key)))}

  @doc """
  The type with the lines of a file on top. `way` says where a command of that file goes: to the thing itself, or
  through its hub.

  In place of the type comes `:lost` when a line is wrong that the thing needs.
  """
  @spec extend(t(), Fields.t(), :command | :by_hub) :: {t() | :lost, [Fields.wrong()]}
  def extend(type, fields, way \\ :command) do
    {type, wrong} =
      {type, []}
      |> each(fields[:keys], &add(&1, &2, way, false))
      |> each(fields[:inputs], &add(&1, &2, way, true))
      |> then(fn {type, wrong} -> {commands_first(type), wrong} end)
      |> each(fields[:rename], &rename/2)
      |> leave_out(fields[:without])
      |> each(List.wrap(fields[:wakes_by]), &wakes_by/2)

    {type, wrong_ask} = ask(type, fields[:ask])

    type =
      for {line, name} <- @values,
          {value, _number} <- List.wrap(fields[line]),
          reduce: type,
          do: (type -> Map.replace!(type, name, value))

    {if(wrong_ask == [], do: type, else: :lost), wrong ++ wrong_ask}
  end

  @doc """
  What is wrong with the line `off after`. A TV, a player or a speaker says something new with each film, so nobody knows since
  when it is on. A camera has no Off.
  """
  @spec no_time(t(), Fields.value() | nil) :: [Fields.wrong()]
  def no_time(_type, nil), do: []

  def no_time(%{is: is, can: can}, {_time, line}) do
    if plays?(is) or "picture" in can,
      do: [
        {line, "only a light, a plug or a group can go off after a time, so take this line out"}
      ],
      else: []
  end

  # The questions of a file take the place of those of its type.
  defp ask(type, nil), do: {type, []}

  defp ask(type, words) do
    type = %{type | ask: [], never_asks?: false}

    case Enum.find(words, &nothing?(type, &1)) do
      nil ->
        each({type, []}, words, &ask_first/2)

      _no when length(words) == 1 ->
        {%{type | never_asks?: true}, []}

      {_no, line} ->
        wrong = "with ask: no, nothing asks first. So write no alone, or take it out"
        {type, [{line, wrong}]}
    end
  end

  # A person can also call a key `No`.
  defp nothing?(type, {word, _line}), do: Word.plain(word) == "no" and find(type, word) == :error

  defp each(type_and_wrong, nil, _change), do: type_and_wrong

  defp each(type_and_wrong, values, change) do
    Enum.reduce(values, type_and_wrong, fn {value, line}, {type, wrong} ->
      case change.(type, value) do
        {:ok, type} -> {type, wrong}
        {:error, text} -> {type, wrong ++ [{line, text}]}
      end
    end)
  end

  defp add(type, {word, command}, way, input?) do
    with {:ok, key} <- name_for(type, word, command),
         do: {:ok, %{type | keys: put(type.keys, key, way, command, input?)}}
  end

  # What a key with this word is in the code. A key that the thing has already only gets another command. Some words are on
  # a remote and in a block too, eg Red. So the keys that such a thing can have come before all others.
  defp name_for(type, word, command) do
    plain = Word.plain(word)

    case find(type, word) do
      {:ok, {:key, %{key: key}}} ->
        {:ok, key}

      _no_key_yet ->
        name_for(
          Enum.find(keys_of(type.can) ++ Key.all(), &(@words[&1] == plain)),
          plain,
          word,
          command
        )
    end
  end

  # A screen sends a key back by its name. So a new key cannot have the name of another one.
  defp name_for(nil, plain, word, command) when is_map_key(@names, plain) do
    label = Key.label(@names[plain])
    {:error, {"write this key like this: #{label}: #{command}", {:word, word, label}}}
  end

  defp name_for(nil, plain, word, _command) do
    if Enum.any?(Panel.blocks(), fn {_block, name} -> Word.plain(name) == plain end),
      do: {:error, "#{word} is a part of a panel, so take another word for this key"},
      else: {:ok, word}
  end

  defp name_for(key, _plain, _word, _command), do: {:ok, key}

  defp put(keys, key, way, command, input? \\ false) do
    if Enum.any?(keys, &(&1.key == key)) do
      Enum.map(keys, &if(&1.key == key, do: %{&1 | way => command}, else: &1))
    else
      new = if is_atom(key), do: named(key), else: %{named_by_text(key) | input?: input?}
      keys ++ [%{new | way => command}]
    end
  end

  defp named_by_text(word),
    do: %{key: word, words: [word], input?: false, command: nil, by_hub: nil}

  defp rename(type, {word, new}) do
    with {:ok, {:key, key}} <- find(type, word),
         :error <- find(%{type | keys: List.delete(type.keys, key)}, new) do
      renamed = %{key | words: [new | key.words]}
      {:ok, %{type | keys: Enum.map(type.keys, &if(&1 == key, do: renamed, else: &1))}}
    else
      :error ->
        {:error, has_no(type, word)}

      {:ok, {:block, _block}} ->
        {:error, "#{word} keeps its own words. Rename only a key or an input"}

      {:ok, _another} ->
        {:error, "#{new} is there already. Take another word"}
    end
  end

  # Two of these words can have a key in common, eg Volume and Mute. So Orac looks for each one in the type as it was.
  defp leave_out({whole, _wrong} = type_and_wrong, words),
    do: each(type_and_wrong, words, &leave_out(&1, &2, whole))

  defp leave_out(type, word, whole) do
    case find(whole, word) do
      {:ok, {:key, key}} ->
        {:ok, %{type | keys: List.delete(type.keys, key), left_out: [key.key | type.left_out]}}

      {:ok, {:block, block}} ->
        keys = keys_of_block(type, block)

        {:ok,
         %{
           type
           | blocks: List.delete(type.blocks, block),
             keys: Enum.reject(type.keys, &(&1.key in keys)),
             left_out: keys ++ type.left_out
         }}

      :error ->
        {:error, has_no(whole, word)}
    end
  end

  # A thing without its remote can still have the volume.
  defp keys_of_block(_type, :remote), do: House.Panel.keys(:remote) -- Key.sound()
  defp keys_of_block(type, :inputs), do: inputs(type)
  defp keys_of_block(_type, :modes), do: []
  defp keys_of_block(_type, block), do: House.Panel.keys(block)

  defp ask_first(type, word) do
    with {:ok, key} <- key(type, word), do: {:ok, %{type | ask: type.ask ++ [key]}}
  end

  defp wakes_by(type, word) do
    with {:ok, key} <- key(type, word), do: {:ok, %{type | wakes_by: key}}
  end

  @doc """
  Whether the file says that this key asks first. `Power` after `ask` is for both ways, On and Off. The one key for on and off can go
  either way, so it asks with each of the three.
  """
  @spec asks_first?(t(), Key.t() | String.t()) :: boolean()
  def asks_first?(%{ask: ask}, :power), do: Enum.any?(Key.power(), &(&1 in ask))

  def asks_first?(%{ask: ask}, key) when key in [:power_on, :power_off],
    do: key in ask or :power in ask

  def asks_first?(%{ask: ask}, key), do: key in ask

  @doc """
  The keys that Claude presses only after a person said yes: those that can turn the thing off, and those after `ask`.

  Orac does not know a key that only a file has. So the command of such a key says whether it can turn the thing off.
  """
  @spec asks(t()) :: [Key.t() | String.t()]
  def asks(%{keys: keys} = type),
    do: for(%{key: key} = one <- keys, asks_first?(type, key) or turns_off?(one), do: key)

  defp turns_off?(%{key: key}) when is_atom(key), do: Key.turns_off?(key)

  # Eg `KEY_POWEROFF`, `PowerToggle` or `Standby`.
  defp turns_off?(%{command: command, by_hub: by_hub}) do
    commands = for "" <> command <- [command, by_hub], do: command
    Enum.any?(commands, &(&1 =~ ~r/power|off|standby|sleep|suspend/i))
  end

  @doc "Whether the thing has a command for this key. Without one, only an action of Home Assistant can do the same."
  @spec command?(t(), Key.t() | String.t()) :: boolean()
  def command?(%{keys: keys}, key),
    do: Enum.any?(keys, &(&1.key == key and (&1.command != nil or &1.by_hub != nil)))

  @doc "The key of the thing with this word, or what is wrong with the word."
  @spec key(t(), String.t()) :: {:ok, Key.t() | String.t()} | {:error, Fix.said()}
  def key(type, word) do
    case find(type, word) do
      {:ok, {:key, %{key: key}}} -> {:ok, key}
      {:ok, {:block, _block}} -> {:error, "#{word} is more than one key. Write one of them"}
      :error -> {:error, has_no(type, word)}
    end
  end

  @doc "The keys of the thing that choose what it shows, eg `HDMI 1`."
  @spec inputs(t()) :: [Key.t() | String.t()]
  def inputs(%{keys: keys}), do: for(%{key: key, input?: true} <- keys, do: key)

  @doc "The input of the thing with this word, or what is wrong with the word."
  @spec input(t(), String.t()) :: {:ok, Key.t() | String.t()} | {:error, Fix.said()}
  def input(type, word) do
    case find(type, word) do
      {:ok, {:key, %{input?: true, key: key}}} ->
        {:ok, key}

      _no_input ->
        inputs = for %{input?: true, words: words} <- type.keys, word <- words, do: word
        {:error, Fix.near("#{a(type)} has no input #{word}", word, inputs)}
    end
  end

  defp find(type, word) do
    plain = Word.plain(word)

    key =
      Enum.find(type.keys, fn %{words: words} -> Enum.any?(words, &(Word.plain(&1) == plain)) end)

    block = Enum.find(type.blocks, &(Word.plain(Panel.blocks()[&1]) == plain))

    cond do
      key -> {:ok, {:key, key}}
      block -> {:ok, {:block, block}}
      true -> :error
    end
  end

  # A word that Orac knows is spelled right, so a hint would be wrong. But the thing can have one that goes on after it, eg
  # `HDMI 1` after `HDMI`.
  defp has_no(type, word) do
    keys = for %{words: words} <- type.keys, word <- words, do: word
    blocks = for block <- type.blocks, do: Panel.blocks()[block]
    near = Word.near(word, keys ++ blocks)
    plain = Word.plain(word)
    known? = Enum.any?(Panel.words(), fn {known, _part} -> Word.plain(known) == plain end)

    if known? and not String.starts_with?(Word.plain(near || ""), plain),
      do: "#{a(type)} has no #{word}, so take it out",
      else: Fix.is_it("#{a(type)} has no #{word}", word, near)
  end

  @doc "The words of these keys, where the thing has another word than `Orac.House.Key`, or where only its files have the key."
  @spec own_words(t(), [Key.t() | String.t()]) :: %{(Key.t() | String.t()) => String.t()}
  def own_words(type, keys) do
    for %{key: key, words: [word | _others]} <- type.keys,
        key in keys,
        is_binary(key) or word != Key.label(key),
        into: %{},
        do: {key, word}
  end

  @doc "The type in a sentence, eg `\"an apple-tv\"`."
  @spec a(t()) :: String.t()
  def a(%{id: id}), do: if(String.first(id) in ~w(a e i o u), do: "an #{id}", else: "a #{id}")

  @doc "The words that a panel of such a thing can have."
  @spec words(t()) :: Panel.parts()
  def words(type) do
    own = for %{key: key, words: words} <- type.keys, word <- words, do: {word, {:key, key, nil}}
    own ++ Panel.words()
  end
end
