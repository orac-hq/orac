defmodule Orac.Files.FirstFileTest do
  use ExUnit.Case, async: true

  import Orac.TestInventory, only: [thing: 3, thing: 4]

  alias Orac.Files.{Catalog, FirstFile, Source, Standard}

  @loft %{area: "Loft", folder: "loft"}

  # The types of Orac, and those of a person first, as `type/2` needs them.
  defp types(own \\ %{}) do
    {own, [], []} = Source.all(own)
    {%{types: types}, []} = Catalog.read(own, Standard.sources())

    {first, others} =
      Enum.split_with(Map.values(types), &(&1.id in Enum.map(own, fn one -> one.id end)))

    first ++ others
  end

  describe "who gets one" do
    test "success: a light, a plug and a player that a person can use, in an area" do
      for entity <- ["light.loft", "switch.loft", "media_player.loft"],
          do: assert(FirstFile.one?(thing(entity, "Loft Thing", "loft")))
    end

    test "failure: one that is hidden, one in no area, and one whose device was never there" do
      lamp = &thing("light.loft", &1, &2, &3)

      for thing <- [
            lamp.("Lamp", "loft", used?: false),
            lamp.("Lamp", nil, []),
            lamp.(nil, "loft", [])
          ],
          do: refute(FirstFile.one?(thing))
    end

    test "failure: a switch that is a part of something gets none, and an outlet is never a part" do
      switch = &thing("switch.loft", "Do not disturb", "loft", [{:part?, true} | &1])
      refute FirstFile.one?(switch.([]))
      assert FirstFile.one?(switch.(class: "outlet"))
    end

    test "success: in no area, the same things wait for a person, but not those of a service" do
      in_no_area = &thing(&1, "Thing", nil, &2)

      for entity <- ["light.a", "switch.a", "media_player.a"],
          do: assert(FirstFile.no_room?(in_no_area.(entity, [])))

      for {entity, more} <- [
            {"light.a", used?: false},
            {"light.a", name: nil},
            {"switch.a", part?: true},
            {"media_player.a", service?: true},
            {"media_player.a", integration: "playstation_network"},
            {"scene.a", []}
          ],
          do: refute(FirstFile.no_room?(in_no_area.(entity, more)))

      # A person can put it into an area, eg a player of a service for music.
      radio = thing("media_player.a", "Radio", "loft", service?: true)
      assert {FirstFile.one?(radio), FirstFile.no_room?(radio)} == {true, false}
    end

    test "failure: a player that takes no key gets none" do
      console = &thing("media_player.loft", "Console", "loft", class: "receiver", integration: &1)
      refute FirstFile.one?(console.("playstation_network"))
      assert FirstFile.one?(console.("xbox"))
    end

    test "invariant: nothing that can open a door or start something else gets one" do
      for kind <- ~w(scene script automation button cover lock siren valve alarm_control_panel
                     input_boolean input_button group remote sensor binary_sensor),
          do: refute(FirstFile.one?(thing(kind <> ".loft", "Loft Thing", "loft")))
    end
  end

  describe "the type" do
    for {integration, class, type} <- [
          {"roku", "tv", "roku-tv"},
          {"roku", "receiver", "roku"},
          {"apple_tv", nil, "apple-tv"},
          {"samsungtv", "tv", "samsung-tv"},
          {"androidtv_remote", "tv", "android-tv"},
          {"androidtv", "tv", "fire-tv"},
          {"braviatv", "tv", "sony-tv"},
          {"philips_js", "tv", "philips-tv"},
          {"panasonic_viera", "tv", "panasonic-tv"},
          {"xbox", nil, "xbox"},
          {"webostv", "tv", "lg-tv"},
          {"epson", "projector", "tv"},
          {"sonos", "speaker", "speaker"},
          {"spotify", nil, "speaker"},
          {"fully_kiosk", nil, "speaker"},
          {"heos", nil, "speaker"},
          {"yamaha_musiccast", nil, "receiver"},
          {"frontier_silicon", nil, "receiver"},
          {"mpd", nil, "speaker"},
          {"squeezebox", nil, "receiver"},
          {"volumio", nil, "speaker"},
          {"lg_soundbar", nil, "receiver"},
          {"openhome", nil, "receiver"},
          {"roon", nil, "speaker"},
          {"devialet", nil, "speaker"},
          {"denonavr", "receiver", "receiver"},
          {"onkyo", "receiver", "receiver"},
          {"soundtouch", "speaker", "receiver"},
          {"plex", nil, "player"},
          {"cast", nil, "player"},
          {nil, nil, "player"}
        ] do
      test "success: a player of #{inspect(integration)} that is #{inspect(class)} is a #{type}" do
        player =
          thing("media_player.loft", "Loft", "loft",
            integration: unquote(integration),
            class: unquote(class)
          )

        assert FirstFile.type(player, types()) == unquote(type)
      end
    end

    # These come by an integration that is for something else, and only the maker or the model says so. The words are those
    # of Home Assistant 2026.12.3.
    for {integration, class, maker, model, type} <- [
          {"apple_tv", nil, "Apple", "HomePod", "speaker"},
          {"apple_tv", nil, "Apple", "HomePod Mini", "speaker"},
          {"apple_tv", nil, "Apple", "HomePod (gen 2)", "speaker"},
          {"apple_tv", nil, "Apple", "AudioAccessory7,1", "speaker"},
          {"apple_tv", nil, "Apple", "AirPort Express (gen 2)", "speaker"},
          {"apple_tv", nil, "Apple", "Music/iTunes", "speaker"},
          {"apple_tv", nil, "Apple", "Apple TV 1", "old-apple-tv"},
          {"apple_tv", nil, "Apple", "Apple TV 2", "old-apple-tv"},
          {"apple_tv", nil, "Apple", "Apple TV 3", "old-apple-tv"},
          {"apple_tv", nil, "Apple", "Apple TV 4", "apple-tv"},
          {"apple_tv", nil, "Apple", "Apple TV 4K", "apple-tv"},
          {"apple_tv", nil, "Apple", "Apple TV 4K (gen 3)", "apple-tv"},
          {"apple_tv", nil, "Apple", "AppleTV16,1", "apple-tv"},
          {"apple_tv", nil, "Apple", "Unknown", "apple-tv"},
          {"apple_tv", nil, "Apple", nil, "apple-tv"},
          {"cast", nil, "Google Inc.", "Google Nest Hub", "speaker"},
          {"cast", nil, "Google Inc.", "Google Nest Hub Max", "speaker"},
          {"cast", nil, "LENOVO", "Lenovo Smart Display 10", "speaker"},
          {"cast", nil, "Google Inc.", "Chromecast Ultra", "player"},
          {"cast", nil, "Sony", "BRAVIA 4K VH2", "player"},
          {"cast", nil, nil, nil, "player"},
          {"androidtv_remote", "tv", "Google", "Chromecast", "android-box"},
          {"androidtv_remote", "tv", "NVIDIA", "SHIELD Android TV", "android-box"},
          {"androidtv_remote", "tv", "Sony", "BRAVIA 4K VH2", "android-tv"},
          {"androidtv_remote", "tv", "TPV", "2021/22 Philips UHD Android TV", "android-tv"},
          {"androidtv_remote", "tv", nil, nil, "android-tv"},
          {"dlna_dmr", nil, "Google", "Google Nest Hub", "player"}
        ] do
      test "success: #{inspect(model)} of #{inspect(maker)} by #{integration} is a #{type}" do
        player =
          thing("media_player.loft", "Loft", "loft",
            integration: unquote(integration),
            class: unquote(class),
            maker: unquote(maker),
            model: unquote(model)
          )

        assert FirstFile.type(player, types()) == unquote(type)
      end
    end

    test "success: a light is one, and nobody knows what is in a plug" do
      assert FirstFile.type(thing("light.loft", "Lamp", "loft", integration: "hue"), types()) ==
               "light"

      assert FirstFile.type(thing("switch.loft", "Plug", "loft", class: "outlet"), types()) == nil
    end

    test "success: a type of a person counts first, and only for what can have it" do
      types =
        types(%{
          "meta/types/my-player.device" => "type: roku\nfits: Roku\n",
          "meta/types/my-box.device" => "type: apple-tv\nfits: apple_tv, androidtv_remote\n",
          "meta/types/my-tablet.device" => "type: player\nfits: fully_kiosk\n",
          "meta/types/old-heater.device" => "type: heater\nfits: shelly\n"
        })

      type = fn entity, more -> FirstFile.type(thing(entity, "Thing", "loft", more), types) end
      assert type.("media_player.loft", integration: "roku", class: "receiver") == "my-player"
      assert type.("media_player.loft", integration: "roku", class: "tv") == "roku-tv"
      assert type.("media_player.loft", integration: "apple_tv", model: "HomePod") == "my-box"
      shield = [integration: "androidtv_remote", class: "receiver", maker: "NVIDIA"]
      assert type.("media_player.loft", shield) == "my-box"
      assert type.("media_player.loft", integration: "fully_kiosk") == "my-tablet"
      assert type.("switch.loft", integration: "shelly") == "old-heater"
      assert type.("light.loft", integration: "shelly") == "light"
    end
  end

  describe "the name" do
    defp name(name, type \\ "light", taken \\ []),
      do: FirstFile.name(thing("light.loft", name, "loft"), type, @loft, taken)

    test "success: it is the one in Home Assistant, without the room" do
      assert name("Loft Reading Lamp") == "reading-lamp"
      assert name("Paper Lantern") == "paper-lantern"
      assert name("LOFT Lampe über dem Bett") == "lampe-über-dem-bett"
    end

    test "success: a thing with the name of its room, or with no letter, has the one of its type" do
      assert name("Loft", "apple-tv") == "apple-tv"
      assert name("LO FT", "speaker") == "speaker"
      assert name("💡") == "light"
      assert name("Loft", nil) == "plug"
    end

    # The type `receiver` is also that of a radio and of a speaker that goes on and off.
    test "success: with the name of its room alone, only what says that it is a receiver is one" do
      for {class, name} <- [{"receiver", "receiver"}, {"speaker", "speaker"}, {nil, "speaker"}] do
        player = thing("media_player.loft", "Loft", "loft", class: class)
        assert FirstFile.name(player, "receiver", @loft, []) == name
      end
    end

    test "success: a name that means something else in a room stays free" do
      assert name("Loft Lights") == "loft-lights"
      assert name("Lights") == "loft-lights"
      assert name("Off") == "loft-off"
    end

    test "success: the second one gets a number, and so does the next one" do
      assert name("Loft Lamp", "light", ["lamp"]) == "lamp-2"
      assert name("Loft Lamp", "light", ["lamp", "lamp-2", "lamp-4"]) == "lamp-3"
    end

    test "success: the panel of the room and a thing never have the same name" do
      room = %{area: "TV", folder: "tv"}
      assert FirstFile.name(thing("media_player.tv", "TV", "tv"), "tv", room, []) == "tv-2"
    end

    test "success: a very long name is cut" do
      long = name("Lamp " <> String.duplicate("on the shelf ", 40))
      assert long == "lamp-on-the-shelf-on-the-shelf-on-the-shelf-on-the"
    end
  end

  describe "the text" do
    test "success: a plug has no type, because a person has to say what is in it" do
      assert FirstFile.text(thing("light.loft", "Lamp", "loft"), types(), []) ==
               "type: light\nentity: light.loft\n"

      assert FirstFile.text(thing("switch.loft", "Plug", "loft"), types(), []) ==
               "entity: switch.loft\n"
    end

    test "success: the other parts of a player are there only when they have other names" do
      player = thing("media_player.loft", "Loft", "loft", integration: "apple_tv")

      beside = fn entities ->
        parts = for entity <- entities, do: thing(entity, "Part", "loft")
        FirstFile.text(player, types(), [player | parts])
      end

      assert beside.(["remote.loft", "binary_sensor.loft_keyboard_focus"]) ==
               "type: apple-tv\nentity: media_player.loft\n"

      assert beside.(["remote.box", "binary_sensor.box_keyboard_focus"]) ==
               "type: apple-tv\nentity: media_player.loft, remote.box\n"

      assert beside.(["remote.loft", "binary_sensor.typing"]) ==
               "type: apple-tv\nentity: media_player.loft, binary_sensor.typing\n"
    end

    test "success: a speaker has no remote, also when Home Assistant has one for it" do
      remote = thing("remote.pod", "Pod", "loft")

      for {type, more} <- [
            {"speaker", integration: "apple_tv", model: "HomePod"},
            {"receiver", integration: "denonavr", class: "receiver"}
          ] do
        pod = thing("media_player.loft", "Loft", "loft", more)

        assert FirstFile.text(pod, types(), [pod, remote]) ==
                 "type: #{type}\nentity: media_player.loft\n"
      end
    end

    test "success: a sensor of another make says nothing about a text" do
      player = thing("media_player.loft", "Loft", "loft", integration: "roku")
      sensor = thing("binary_sensor.loft_headphones", "Headphones", "loft")

      assert FirstFile.text(player, types(), [player, sensor]) ==
               "type: roku\nentity: media_player.loft\n"
    end
  end
end
