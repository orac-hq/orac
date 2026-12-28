defmodule Orac.Files.SameBox do
  @moduledoc """
  Finds a TV, a box or a speaker that Home Assistant has a second time.

  The integration of its maker brings a TV with all its keys. SmartThings, HomeKit Device, Google Cast and DLNA bring the same
  TV once more, with little more than its volume. Music Assistant brings each speaker once more that it plays on. A person sees
  one thing. So Orac takes the one that comes from nearest to the thing itself.

  Home Assistant makes one device of two when it knows by their MAC that they are one. Google Cast tells no MAC. So in one
  area, these are the same too, if two integrations bring them and at least one of the two is named above:

  - Two with the same model. A TV with Android tells it to Google Cast and to the remote in the same words.
  - Two with the same name. But the name of the room alone proves nothing: an Apple TV and a TV can both be `Living Room`. And
    for a stick of Google only the model counts, because it often has the name of the TV that it is plugged into. A TV of
    Google Cast is never the same as a speaker.
  - Two TVs of the same maker, when each of the two integrations has only one of this maker there. A TV of Sony has one model
    in the shop, and another one in Android.

  Music Assistant has no speaker of its own, so there the same name is enough.

  A TV of Sony or Philips with Android inside can come from its maker and from Android TV Remote, each time with a whole remote. Orac
  takes the one of the maker, because it also knows what is on. A box with Android can have the name of the TV, so the name proves
  nothing here.

  While a thing is in no area, less is sure, and `twice?/3` says what counts.
  """

  alias Orac.Files.Word
  alias Orac.HomeAssistant.Inventory

  # What brings a thing that can be there from its maker too. Of these, the first one has the most to offer.
  @again ~w(smartthings homekit_controller cast dlna_dmr music_assistant)

  # The integrations of makers whose TVs can come from Android TV Remote too.
  @with_android ~w(braviatv philips_js)

  @speakers ~w(speaker receiver)

  @doc """
  The one that stands for the same thing and has more to offer, or `nil`. `others` can have this one too. `area` is the name of
  its area.
  """
  @spec better(Inventory.thing(), others :: [Inventory.thing()], area :: String.t()) ::
          Inventory.thing() | nil
  # Before a thing has told its name, nobody knows what it is.
  def better(%{name: nil}, _others, _area), do: nil

  def better(thing, others, area) do
    there = for other <- others, other.area == thing.area and player?(other), do: other

    found =
      for other <- there,
          offers_more?(other, thing),
          same?(thing, other, [area]) or only_tv_of_its_maker?(thing, other, there),
          do: other

    with %{} = other <- Enum.min_by(found, &{rank(&1), &1.entity}, fn -> nil end),
         do: better(other, others, area) || other
  end

  @doc """
  Whether a thing in no area is there once more, under the same name and with more to offer. A person would get the same
  question twice. So nobody has to say where this one is. `others` has the things of the whole house, and `areas` has the
  names of its areas.

  The same model counts here, or a name that is more than that of an area. But two makers have made two things, eg an Apple TV
  and a TV that are both `Cinema`. And nothing else in the house can be meant: two equal TVs in two rooms are there four times,
  and nobody knows which two of these are one. So all four stay.
  """
  @spec twice?(Inventory.thing(), others :: [Inventory.thing()], areas :: [String.t()]) ::
          boolean()
  def twice?(%{name: nil}, _others, _areas), do: false

  def twice?(thing, others, areas) do
    named_alike = Enum.filter(others, &(player?(&1) and same_name?(thing, &1)))

    stands_for? = fn better, thing ->
      rank(better) < rank(thing) and apart?(better, thing) and not two_makers?(thing, better) and
        same?(thing, better, areas)
    end

    Enum.any?(named_alike, fn better ->
      stands_for?.(better, thing) and
        not Enum.any?(named_alike, fn other ->
          (one_more?(other, better) and stands_for?.(other, thing)) or
            (one_more?(other, thing) and stands_for?.(better, other))
        end)
    end)
  end

  # Another device of the same integration.
  defp one_more?(one, other), do: one.integration == other.integration and apart?(one, other)

  defp apart?(one, other), do: (one.device || one.entity) != (other.device || other.entity)

  # Music Assistant names itself as the maker.
  defp two_makers?(%{integration: "music_assistant"}, _other), do: false

  defp two_makers?(thing, other),
    do: maker(thing) != maker(other) and "" not in [maker(thing), maker(other)]

  defp offers_more?(other, %{integration: "androidtv_remote"} = thing),
    do: other.integration in @with_android and player?(thing)

  defp offers_more?(other, thing), do: rank(other) < rank(thing)

  # Google Cast says of a speaker that it is one. So a speaker is never a TV that is there twice.
  defp rank(%{integration: "cast", class: class}) when class in @speakers, do: 0

  # A plug of SmartThings can have the name of the TV that it gives power to. It is another thing all the same.
  defp rank(%{integration: integration} = thing) do
    if player?(thing), do: (Enum.find_index(@again, &(&1 == integration)) || -1) + 1, else: 0
  end

  defp player?(thing), do: Inventory.kind(thing) == "media_player"

  # The name of one of these areas alone proves nothing.
  defp same?(%{device: "" <> device}, %{device: device}, _areas), do: true

  defp same?(%{integration: "music_assistant"} = thing, other, _areas),
    do: same_name?(thing, other)

  defp same?(%{integration: "cast"}, %{class: class}, _areas) when class in @speakers, do: false

  defp same?(%{integration: "androidtv_remote"} = thing, other, _areas),
    do: same_model?(thing, other)

  defp same?(thing, other, areas) do
    same_model?(thing, other) or
      (same_name?(thing, other) and not of_google?(thing) and
         Enum.all?(areas, &(Word.without_room(thing.name, &1) != "")))
  end

  defp same_model?(%{model: one}, %{model: other}), do: same_word?(one, other)

  # The name of its device is there before the thing itself.
  defp same_name?(%{name: name}, other), do: same_word?(name, other.name || other.device_name)

  defp same_word?(one, other) do
    word = Word.slug(one || "")
    word != "" and word == Word.slug(other || "")
  end

  defp only_tv_of_its_maker?(thing, other, there) do
    maker(thing) == maker(other) and maker(thing) != "" and not of_google?(thing) and
      Enum.all?([thing, other], &(tv?(&1) and alone?(&1, there)))
  end

  defp alone?(tv, there) do
    not Enum.any?(there, fn other ->
      other.entity != tv.entity and other.integration == tv.integration and
        maker(other) == maker(tv) and tv?(other)
    end)
  end

  # Google Cast says nothing of a TV, only of a speaker.
  defp tv?(%{class: class, integration: integration}),
    do: class == "tv" or (integration == "cast" and class not in @speakers)

  # The first word of it, because one integration says Samsung, and another one Samsung Electronics. TPV makes the TVs of Philips, and
  # Android says so.
  defp maker(%{maker: maker}) do
    with "tpv" <- (maker || "") |> Word.slug() |> String.split("-") |> hd(), do: "philips"
  end

  defp of_google?(thing), do: maker(thing) == "google"
end
