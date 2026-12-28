defmodule OracWeb.OpenPageTest do
  use OracWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Orac.{House, HouseCase}
  alias OracWeb.TestHouse

  # A page that stays open gets only what changes in the house. All the same, it has to show what a page shows that opens now.

  # Each kind of page, with the room that this screen used last.
  @pages [
    {"/", "home/the-den"},
    {"/", "home/the-cellar"},
    {"/rooms", "home/the-den"},
    {"/settings", "home/the-den"},
    {"/devices/home/the-den", "home/the-den"},
    {"/devices/home/the-den/speaker", "home/the-den"},
    {"/devices/home/the-barn", "home/the-den"},
    {"/devices/home/the-barn/lights", "home/the-den"},
    {"/devices/home/the-barn/reading-lamp", "home/the-den"},
    {"/devices/home/the-barn/evening", "home/the-den"}
  ]

  setup %{conn: conn, test: test} do
    house = TestHouse.start_with_the_barn(test)
    TestHouse.set_up_the_cellar(house)
    conn = init_test_session(conn, %{"house" => house})
    %{conn: conn, house: house, open: Enum.map(@pages, &open(conn, &1))}
  end

  test "invariant: after each change in the house, an open page shows what a new one shows", %{
    conn: conn,
    house: house,
    open: open
  } do
    for change <- goes_on() ++ goes_off(), reduce: shown(open) do
      before ->
        say(house, [change])
        refute shown(open) == before
        assert_as_new(open, conn)
    end
  end

  test "invariant: the same, when all things change at the same moment", %{
    conn: conn,
    house: house,
    open: open
  } do
    for changes <- [goes_on(), goes_off()], reduce: shown(open) do
      before ->
        say(house, changes)
        refute shown(open) == before
        assert_as_new(open, conn)
    end
  end

  # What Home Assistant says of each thing. Each line changes at least one of the pages. Some change only a level or a colour.
  defp goes_on do
    [
      {"remote.the_den", HouseCase.hub_report("PowerOff", "Watch TV")},
      {"remote.the_den", HouseCase.hub_report("Watch TV")},
      {"media_player.the_den", HouseCase.speaker_report(45)},
      {"media_player.the_den", HouseCase.speaker_report(45, true)},
      {"media_player.cellar_roku", %{state: "standby", attributes: %{}}},
      on("light.barn_ceiling", %{"brightness" => 153}),
      on("light.barn_ceiling", %{"brightness" => 77}),
      on("light.barn_reading_lamp", %{"color_mode" => "xy", "hs_color" => [240.0, 100.0]}),
      on("light.barn_reading_lamp", %{"color_mode" => "color_temp", "color_temp_kelvin" => 2700}),
      on("switch.barn_christmas_tree")
    ]
  end

  defp goes_off do
    [
      off("light.barn_reading_lamp"),
      off("switch.barn_christmas_tree"),
      off("light.barn_ceiling"),
      {"remote.the_den", HouseCase.hub_report("Watch TV", "PowerOff")},
      {"remote.the_den", HouseCase.hub_report("PowerOff")}
    ]
  end

  defp on(entity, says \\ %{}), do: {entity, HouseCase.switched(entity, "on", says)}
  defp off(entity), do: {entity, HouseCase.switched(entity, "off")}

  # The house finds all of them at once, because it stood still.
  defp say(house, changes) do
    :ok = :sys.suspend(house)
    for {entity, report} <- changes, do: HouseCase.say(house, {:state, entity, report})
    :ok = :sys.resume(house)
    House.rooms(house)
  end

  defp open(conn, {path, room}) do
    {:ok, page, _html} = conn |> put_connect_params(%{"last_room" => room}) |> live(path)
    page
  end

  defp shown(pages) when is_list(pages), do: Enum.map(pages, &shown/1)
  defp shown(page), do: page |> element("#screen") |> render()

  defp assert_as_new(open, conn) do
    for {page, address} <- Enum.zip(open, @pages) do
      new = open(conn, address)
      assert {address, shown(page)} == {address, shown(new)}
      :ok = GenServer.stop(new.pid)
      shown(page)
    end
  end
end
