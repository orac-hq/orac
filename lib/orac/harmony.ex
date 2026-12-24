defmodule Orac.Harmony do
  @moduledoc """
  What the app keeps of the set-up of a Harmony Hub.

  A hub knows its activities, its devices, the television that shows each activity and the input for it,
  and the device and the command behind each key of it. Its answer also holds addresses and account data.
  `summary/2` leaves those out. Its result is one of the hubs in `priv/harmony.json`.
  """

  alias Jason.OrderedObject

  @power_off "PowerOff"

  @doc "The activity that a hub runs while its room is off."
  @spec power_off() :: String.t()
  def power_off, do: @power_off

  @doc "The activities and the devices of a hub, from the hub's own answer."
  @spec summary(String.t(), map()) :: OrderedObject.t()
  def summary(name, config) do
    devices = Map.new(config["device"], &{&1["id"], &1["label"]})

    object(
      name: name,
      activities:
        config["activity"]
        |> Enum.reject(&(&1["label"] == @power_off))
        |> Enum.sort_by(& &1["activityOrder"])
        |> Enum.map(fn activity ->
          object(
            name: activity["label"],
            television: devices[activity["roles"]["DisplayActivityRole"]],
            input: input(activity, config["device"]),
            keys: keys(activity, devices)
          )
        end),
      devices:
        Enum.map(config["device"], fn device ->
          object(
            name: device["label"],
            type: device["deviceTypeDisplayName"],
            keys: keys(device, devices)
          )
        end)
    )
  end

  # The name of the key that switches the television to this activity. The hub has the input in words, eg
  # "HDMI 1", and the television has a key with nearly the same name, eg "InputHdmi1".
  defp input(activity, devices) do
    id = activity["roles"]["DisplayActivityRole"]

    with %{"Input" => words} <- activity["fixit"][id],
         %{} = television <- Enum.find(devices, &(&1["id"] == id)) do
      names = Enum.map(functions(television), & &1["name"])
      Enum.find(names, &(plain(&1) == plain("Input" <> words)))
    else
      _no_television_or_no_input -> nil
    end
  end

  defp plain(name), do: name |> String.replace(~r/[^a-zA-Z0-9]/, "") |> String.downcase()

  defp functions(%{"controlGroup" => groups}), do: Enum.flat_map(groups, & &1["function"])

  defp keys(activity_or_device, devices) do
    activity_or_device
    |> functions()
    |> Enum.map(fn function ->
      action = Jason.decode!(function["action"])

      {function["name"],
       object(device: Map.fetch!(devices, action["deviceId"]), command: action["command"])}
    end)
    |> Enum.uniq()
    |> Enum.sort_by(&elem(&1, 0))
    |> OrderedObject.new()
  end

  # The order of the keys is fixed, so that a new file differs only where the hub does.
  defp object(pairs),
    do: OrderedObject.new(for {key, value} <- pairs, do: {to_string(key), value})
end
