defmodule Orac.Files.SameBox do
  @moduledoc """
  Finds a TV, a box or a speaker that Home Assistant has a second time.

  The integration of its maker brings a TV with all its keys. SmartThings, HomeKit Device, Google Cast and DLNA bring the same
  TV once more, with little more than its volume. Music Assistant brings each speaker once more that it plays on. A person sees
  one thing. So Orac takes the one that comes from nearest to the thing itself.

  Home Assistant makes one device of two when it knows by their MAC that they are one. Google Cast tells no MAC. So in one
  area, these are the same too:

  - Two with the same model. A TV with Android tells it to Google Cast and to the remote in the same words.
  - Two with the same name. But the name of the room alone proves nothing: an Apple TV and a TV can both be `Living Room`. And
    for a stick of Google only the model counts, because it often has the name of the TV that it is plugged into.
  - Two TVs of the same maker, when each of the two integrations has only one of this maker there. A TV of Sony has one model
    in the shop, and another one in Android.

  Music Assistant has no speaker of its own, so there the same name is enough.
  """

  alias Orac.Files.Word
  alias Orac.HomeAssistant.Inventory

  # What brings a thing that can be there from its maker too. Of these, the first one has the most to offer.
  @again ~w(smartthings homekit_controller cast dlna_dmr music_assistant)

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
    rank = rank(thing)
    there = for other <- others, other.area == thing.area and player?(other), do: other

    found =
      for other <- there,
          rank(other) < rank,
          same?(thing, other, area) or only_tv_of_its_maker?(thing, other, there),
          do: other

    with %{} = other <- Enum.min_by(found, &{rank(&1), &1.entity}, fn -> nil end),
         do: better(other, others, area) || other
  end

  # Google Cast says of a speaker that it is one. So a speaker is never a TV that is there twice.
  defp rank(%{integration: "cast", class: class}) when class in @speakers, do: 0

  # A plug of SmartThings can have the name of the TV that it gives power to. It is another thing all the same.
  defp rank(%{integration: integration} = thing) do
    if player?(thing), do: (Enum.find_index(@again, &(&1 == integration)) || -1) + 1, else: 0
  end

  defp player?(thing), do: Inventory.kind(thing) == "media_player"

  defp same?(%{device: "" <> device}, %{device: device}, _area), do: true

  defp same?(%{integration: "music_assistant"} = thing, other, _area),
    do: same_name?(thing, other)

  defp same?(%{integration: "cast"}, %{class: class}, _area) when class in @speakers, do: false

  defp same?(thing, other, area) do
    same_model?(thing, other) or
      (same_name?(thing, other) and not of_google?(thing) and
         Word.without_room(thing.name, area) != "")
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

  # The first word of it, because one integration says Samsung, and another one Samsung Electronics.
  defp maker(%{maker: maker}), do: (maker || "") |> Word.slug() |> String.split("-") |> hd()
  defp of_google?(thing), do: maker(thing) == "google"
end
