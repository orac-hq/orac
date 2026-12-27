defmodule OracWeb.Preview do
  @moduledoc """
  What the text of a file makes, on the page Files: the panel of a thing or of an activity, or the tiles of a room.

  The parts of the other pages draw it, so it looks as it does there. It is a picture. A push on it does nothing, and a
  screen reader goes past it.
  """

  use OracWeb, :html

  import OracWeb.Panels, only: [group?: 1, levels: 1, panel: 1, rows: 1]
  import OracWeb.Screens, only: [line_of_room: 1, things: 1, things_of_room: 1]

  alias OracWeb.Tiles

  attr :rooms, :list, required: true, doc: "as `Orac.Editor.check/5` gives them for this text"
  attr :shows, :any, required: true, doc: "as `Orac.House.Preview` has it"
  attr :from_its_end?, :boolean, default: false, doc: "whether the end is in sight first"

  def preview(%{rooms: rooms, shows: shows} = assigns) do
    assigns = assign(assigns, room: Enum.find(rooms, &(&1.id == elem(shows, 1))))

    ~H"""
    <div id="preview" class={["preview", @from_its_end? && "from-its-end"]}>
      <div inert class={page(@shows, @room)}>{picture(@shows, assigns)}</div>
    </div>
    """
  end

  # The page of a device has other colours than the rest (assets/css/app.css), and so has this picture of it.
  defp page({:device, _room_id, id}, room) do
    %{panel: panel} = Enum.find(room.devices, &(&1.id == id))
    if panel.rows != [] and not group?(panel), do: "of-a-device"
  end

  defp page(_shows, _room), do: nil

  # All keys look as if they worked, because the text is about what is there.
  defp picture({:device, _room_id, id}, assigns) do
    device = Enum.find(assigns.room.devices, &(&1.id == id))
    thing(assigns, %{device | keys: device.has}, levels(device))
  end

  defp picture({:activity, _room_id, remote}, assigns),
    do: thing(assigns, remote, %{volume: assigns.room.volume})

  # A room has a line on the page of the rooms, and a page of its own. A thing can be on both, and an id only once on a page.
  # So the room of the line has another id.
  defp picture({:room, _room_id}, assigns) do
    ~H"""
    <div class="its-pages">
      <.line_of_room
        rooms={@rooms}
        room={%{@room | id: "line-of-#{@room.id}"}}
        number={0}
        here?={false}
        silent={[]}
        ring={nil}
        refused={nil}
      />
      <.things_of_room rooms={@rooms} room={@room} silent={[]} ring={nil} refused={nil} buttons={[]} />
    </div>
    """
  end

  # A thing with no panel has only its tile.
  defp thing(assigns, %{id: id, panel: %{rows: []}}, _levels) do
    assigns = assign(assigns, items: tiles(assigns, [{:tile, id, nil}]))

    ~H"""
    <div class="things only-one"><.things items={@items} refused={nil} /></div>
    """
  end

  defp thing(assigns, thing, levels) do
    assigns = assign(assigns, thing: thing, levels: levels)

    ~H"""
    <.panel rows={rows(@thing.panel)} thing={@thing} buttons={[]} levels={@levels}>
      <:tiles :let={parts}>
        <.things items={tiles(assigns, parts)} refused={nil} />
      </:tiles>
    </.panel>
    """
  end

  defp tiles(%{rooms: rooms, room: room}, parts), do: Tiles.items(rooms, room, parts)
end
