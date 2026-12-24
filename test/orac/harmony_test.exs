defmodule Orac.HarmonyTest do
  use ExUnit.Case, async: true

  alias Orac.Harmony

  # The shape of a hub's own answer, with the kinds of field that must not reach the file.
  @config %{
    "activity" => [
      %{"id" => "-1", "label" => "PowerOff", "controlGroup" => []},
      %{
        "id" => "3",
        "label" => "Play Music",
        "activityOrder" => 2,
        "roles" => %{"VolumeActivityRole" => "10"},
        "controlGroup" => []
      },
      %{
        "id" => "2",
        "label" => "Watch TV",
        "activityOrder" => 1,
        "roles" => %{"ChannelChangingActivityRole" => "10", "DisplayActivityRole" => "20"},
        "fixit" => %{"20" => %{"id" => "20", "Power" => "On", "Input" => "Antenna"}},
        "controlGroup" => [
          %{
            "name" => "Channel",
            "function" => [
              %{
                "name" => "ChannelUp",
                "action" => ~s({"command":"ChannelUp","type":"IRCommand","deviceId":"20"})
              }
            ]
          }
        ]
      },
      %{
        "id" => "1",
        "label" => "Watch Films",
        "activityOrder" => 0,
        "roles" => %{"DisplayActivityRole" => "20"},
        "fixit" => %{
          "10" => %{"id" => "10", "Power" => "On"},
          "20" => %{"id" => "20", "Power" => "On", "Input" => "HDMI 1"}
        },
        "controlGroup" => [
          %{
            "name" => "NavigationBasic",
            "function" => [
              %{
                "name" => "Select",
                "action" => ~s({"command":"OK","type":"IRCommand","deviceId":"10"})
              }
            ]
          }
        ]
      }
    ],
    "device" => [
      %{
        "id" => "10",
        "label" => "Player",
        "deviceTypeDisplayName" => "AppleTV",
        "BTAddress" => "a Bluetooth address",
        "uuid" => "a network name",
        "controlGroup" => []
      },
      %{
        "id" => "20",
        "label" => "Television",
        "deviceTypeDisplayName" => "Television",
        "controlGroup" => [
          %{
            "name" => "Miscellaneous",
            "function" =>
              for name <- ["InputHdmi11", "InputHdmi1"] do
                action = ~s({"command":"#{name}","type":"IRCommand","deviceId":"20"})
                %{"name" => name, "action" => action}
              end
          }
        ]
      }
    ],
    "global" => %{"timeStampHash" => "an account"}
  }

  test "success: the summary has the activities in the hub's order, without the one for off" do
    assert Enum.map(summary()["activities"], & &1["name"]) ==
             ["Watch Films", "Watch TV", "Play Music"]
  end

  test "success: each activity has the television that shows it, or none" do
    assert Enum.map(summary()["activities"], & &1["television"]) ==
             ["Television", "Television", nil]
  end

  test "success: each activity has the key of its television for its input" do
    [films | _others] = summary()["activities"]
    assert films["input"] == "InputHdmi1"
  end

  test "failure: it has none when the television has no such key, or when no television shows it" do
    [_films, tv, music] = summary()["activities"]
    assert [tv["input"], music["input"]] == [nil, nil]
  end

  test "success: each key of an activity has its device and the command of that device" do
    [films | _others] = summary()["activities"]
    assert films["keys"] == %{"Select" => %{"device" => "Player", "command" => "OK"}}
  end

  test "invariant: the summary holds nothing about a device but its name, its type and its keys" do
    inputs =
      for name <- ["InputHdmi1", "InputHdmi11"],
          into: %{},
          do: {name, %{"device" => "Television", "command" => name}}

    assert summary()["devices"] == [
             %{"name" => "Player", "type" => "AppleTV", "keys" => %{}},
             %{"name" => "Television", "type" => "Television", "keys" => inputs}
           ]
  end

  test "invariant: the summary holds nothing but the name, the activities and the devices" do
    assert summary() |> Map.keys() |> Enum.sort() == ["activities", "devices", "name"]
  end

  defp summary, do: "Den Hub" |> Harmony.summary(@config) |> Jason.encode!() |> Jason.decode!()
end
