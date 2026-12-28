defmodule Orac.Files.FirstFile do
  @moduledoc """
  The file that Orac writes for a thing of Home Assistant that has none, eg `home/loft/apple-tv.device`:

      type: apple-tv
      entity: media_player.loft

  A person can change it later, as any other file.

  Only lights, plugs, switches, TVs, players and speakers get one. A scene and a script get none, because each can open a
  door or turn an alarm off. Orac never starts one, also not with a file that a person has written
  (`Orac.HomeAssistant.Allowed`).

  A switch gets none when it only sets something in another thing or in a program, eg `Do not disturb` in a speaker. And
  neither does a player that takes no key, or the one with which a voice assistant speaks.
  """

  alias Orac.Files.{Type, Word}
  alias Orac.HomeAssistant.Inventory
  alias Orac.House.Appliance

  # The types that each kind of entity can have.
  @types %{
    "light" => ["light"],
    "switch" => ["switch", "light"],
    "media_player" => ["tv", "player", "speaker"]
  }

  # What Home Assistant says of a player, and its type when none fits its integration.
  @classes %{"tv" => "tv", "projector" => "tv", "speaker" => "speaker", "receiver" => "speaker"}

  # The integrations whose players take no key. Home Assistant only says what runs on them.
  @no_keys ~w(playstation_network)

  # The longest name of a file, in characters.
  @longest 50

  @typedoc "The room of a thing: the name of its area, and the name of its folder as a part of an id."
  @type room :: %{area: String.t(), folder: String.t()}

  @doc "Whether such a thing gets a file by itself, now or as soon as it is in an area."
  @spec sometime?(Inventory.thing()) :: boolean()
  def sometime?(thing), do: one?(thing) or no_room?(thing)

  @doc "Whether such a thing gets a file by itself. It has to be there for a person, and in an area."
  @spec one?(Inventory.thing()) :: boolean()
  def one?(%{area: area} = thing), do: area != nil and for_a_person?(thing)

  @doc "Whether a thing would get one in an area, and is in none. A service is in no room, eg one that plays music."
  @spec no_room?(Inventory.thing()) :: boolean()
  def no_room?(%{area: area, service?: service?} = thing),
    do: area == nil and not service? and for_a_person?(thing)

  # It has a name once its device was there. A part of something else gets no file, and an outlet is never such a part.
  defp for_a_person?(%{used?: used?, name: name, part?: part?} = thing) do
    used? and name != nil and is_map_key(@types, Inventory.kind(thing)) and
      thing.integration not in @no_keys and (not part? or thing.class == "outlet")
  end

  @doc """
  The type for this thing, or `nil`. A plug and a switch have none, because nobody but a person knows what is in them. But a
  person can have a type of their own that fits. `types` has those of a person first.
  """
  @spec type(Inventory.thing(), [Type.t()]) :: String.t() | nil
  def type(%{class: class, integration: integration} = thing, types) do
    kind = Inventory.kind(thing)

    fitting =
      for type <- types,
          Type.fits?(type, integration),
          Enum.any?(@types[kind], &(&1 in type.is)),
          do: type

    case Enum.find(fitting, List.first(fitting), &("tv" in &1.is == (class == "tv"))) do
      nil -> kind |> type_for(class) |> by_its_make(thing)
      type -> by_its_make(type.id, thing)
    end
  end

  # Some integrations bring something else too, and only its model or its maker says so. Another type that a person has made
  # for the integration stays.
  #
  # The integration Apple TV has each HomePod and each AirPort Express too. An Apple TV that is new to it has the name that
  # Apple uses, eg `AppleTV14,1`. One that it has never reached has no model.
  defp by_its_make("apple-tv", %{model: "" <> model}) do
    model = Word.slug(model)

    cond do
      model in ["apple-tv-1", "apple-tv-2", "apple-tv-3"] -> "old-apple-tv"
      String.starts_with?(model, ["apple-tv", "appletv", "unknown"]) -> "apple-tv"
      true -> "speaker"
    end
  end

  # Google Cast says nothing more of a display than of a Chromecast.
  defp by_its_make("player", %{integration: "cast", model: "" <> model}) do
    if String.contains?(Word.slug(model), ["nest-hub", "smart-display"]),
      do: "speaker",
      else: "player"
  end

  # These two make no TV.
  defp by_its_make("android-tv", %{maker: "" <> maker}),
    do: if(Word.slug(maker) in ["google", "nvidia"], do: "android-box", else: "android-tv")

  defp by_its_make(type, _thing), do: type

  defp type_for("light", _class), do: "light"
  defp type_for("switch", _class), do: nil
  defp type_for("media_player", class), do: Map.get(@classes, class, "player")

  @doc "What a thing of this type is, eg `[\"my-box\", \"apple-tv\", \"player\"]`. `types` is as for `type/2`."
  @spec is(type :: String.t() | nil, [Type.t()]) :: [String.t()]
  def is(type, types), do: Enum.find_value(types, List.wrap(type), &(&1.id == type && &1.is))

  @doc """
  The name of the file, with no ending: the name of the thing without that of its room. `taken` has the names that are in
  this folder already.
  """
  @spec name(Inventory.thing(), type :: String.t() | nil, room(), taken :: [String.t()]) ::
          String.t()
  def name(%{name: name, class: class}, type, %{area: area, folder: folder}, taken) do
    short = Word.without_room(name, area)

    # Many players have only the name of their room.
    names = if Word.slug(short) == "", do: [], else: [short, name, "#{area} #{name}"]
    names = for one <- names, do: one |> Word.slug() |> String.slice(0, @longest) |> Word.slug()

    names
    |> Enum.find(called(type, class), &(&1 not in [folder | Word.kept()]))
    |> free(folder, taken)
  end

  # A thing that has only the name of its room. Among those with the type `receiver`, Home Assistant says which one is a
  # receiver, and the others are speakers and radios.
  defp called(nil, _class), do: "plug"
  defp called("receiver", class) when class != "receiver", do: "speaker"
  defp called(type, _class), do: type

  @doc "This name, or the next one that a device can have in this folder. `taken` has the names that are there already."
  @spec free(name :: String.t(), folder :: String.t(), taken :: [String.t()]) :: String.t()
  def free(name, folder, taken), do: Word.free(name, [folder | Word.kept()] ++ taken)

  @doc "The text of the file. `types` is as for `type/2`, and `beside` has the other things of the same device."
  @spec text(Inventory.thing(), [Type.t()], beside :: [Inventory.thing()]) :: String.t()
  def text(thing, types, beside) do
    type = type(thing, types)
    parts = parts(thing, is(type, types), beside)
    entity = "entity: #{Enum.join([thing.entity | parts], ", ")}\n"
    if type, do: "type: #{type}\n" <> entity, else: entity
  end

  # The integration Apple TV has a remote for a HomePod too. A speaker needs none.
  defp parts(_speaker, [type | _], _beside) when type in ["speaker", "receiver"], do: []

  # The remote of a player, and what says that an Apple TV waits for a text. They have the name of the player, unless a
  # person has changed one. Then the file has to say theirs, because `Orac.House.Appliance` looks for the same name.
  defp parts(%{entity: "media_player." <> id}, is, beside) do
    remote = other(beside, "remote." <> id)
    field = Appliance.text_field(remote || "remote." <> id)
    Enum.filter([remote, "apple-tv" in is && other(beside, field)], & &1)
  end

  defp parts(_light_or_plug, _is, _beside), do: []

  # The entity of the same kind when it has another name than this one.
  defp other(beside, entity) do
    [kind, _name] = String.split(entity, ".", parts: 2)
    there = for %{used?: true} = one <- beside, Inventory.kind(one) == kind, do: one.entity
    if entity not in there, do: List.first(there)
  end
end
