defmodule OracWeb.Screens do
  @moduledoc """
  The pages: the remote of one room, the tiles of every room, the devices of every room, and one
  device.

  They draw what `Orac.House` gives them. They hold no list of rooms, tiles or devices, so one that
  is added shows here with no change. The remote has a place for each key of a classic remote, and it
  lights the keys that work now. The page of a device has the same remote, with only the parts that
  the device has, and a key with a name for everything else that it has.
  """

  use OracWeb, :html

  import OracWeb.Parts
  import OracWeb.Type

  alias Orac.House.{Device, Room}
  alias OracWeb.SentText

  @doc "The way to the other pages. The page of one device belongs to the devices."
  attr :page, :atom, required: true
  attr :screen, :atom, required: true, doc: "as `OracWeb.Buttons` names it"

  def pages(assigns) do
    assigns = assign(assigns, here: if(assigns.page == :device, do: :devices, else: assigns.page))

    ~H"""
    <nav id="pages" class="pages">
      <button
        :for={{page, name} <- [home: "Remote", rooms: "Rooms", devices: "Devices"]}
        type="button"
        id={"page-#{page}"}
        phx-click={go(page)}
        aria-current={page == @here && "page"}
        data-codes={Buttons.on?(@screen, {:go, page}) && Buttons.codes({:go, page}, words(@screen))}
        class={page == @here && "light bg-paper text-ink"}
      >
        {name}
        <.button_name
          :if={page != @here and Buttons.on?(@screen, {:go, page})}
          action={{:go, page}}
          has={words(@screen)}
        />
      </button>
    </nav>
    """
  end

  defp words(screen) when screen in [:chat, :asking], do: :chat
  defp words(_screen), do: []

  @doc "The way to the chat, at the top right of each page."
  def talk_key(assigns) do
    ~H"""
    <button
      type="button"
      id="page-chat"
      aria-label="Talk to Claude"
      phx-click={JS.patch(~p"/chat")}
      data-codes={Buttons.codes({:go, :chat})}
      class="talk-key"
    >
      <.icon name="talk" class="h-6" />
      <.button_name action={{:go, :chat}} />
    </button>
    """
  end

  defp go(:home), do: JS.patch(~p"/")
  defp go(:rooms), do: JS.patch(~p"/rooms")
  defp go(:devices), do: JS.patch(~p"/devices")

  @doc """
  The name of the room or the device that a page is about, on the way to another page.
  """
  attr :to, :atom, required: true
  attr :label, :string, required: true
  attr :has, :any, default: [], doc: "as `OracWeb.Buttons.name/2` takes it"

  attr :button?, :boolean,
    default: false,
    doc: "for a way that the pages at the bottom do not name"

  slot :inner_block, required: true

  def name_key(assigns) do
    ~H"""
    <button
      type="button"
      id={"to-#{@to}"}
      aria-label={@label}
      phx-click={go(@to)}
      data-codes={Buttons.codes({:go, @to}, @has)}
      class="name-key"
    >
      <span class="flex flex-none flex-col items-center gap-0.5">
        <.icon name="back" class="h-5" />
        <.button_name :if={@button?} action={{:go, @to}} />
      </span>
      {render_slot(@inner_block)}
    </button>
    """
  end

  # ---- The home page

  @doc "The remote of one room, with its tiles above the keys."
  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :ring, :any, required: true, doc: "as `OracWeb.Ring.place/2` gives it, or `nil`"
  attr :refused, :any, required: true, doc: "the place of a tile whose last push was refused"

  attr :not_taken, :string,
    default: nil,
    doc: "the name of the device that did not take the last key"

  attr :sent, :any, default: nil, doc: "as `OracWeb.SentText` has it"

  def home(assigns) do
    nothing = if silent?(assigns.rooms), do: :no_answer, else: nothing(assigns.room, :tiles)
    assigns = assign(assigns, nothing: nothing, text: SentText.field(assigns.sent, assigns.room))

    ~H"""
    <header class="top">
      <.name_key to={:rooms} label={"#{@room.name}, change the room"}>
        <span id="room-name" class="line-clamp-2">{@room.name}</span>
      </.name_key>
      <div :if={!@nothing} id="tiles" class="tiles-row">
        <.room_tiles room={@room} ring={@ring} refused={@refused} />
      </div>
      <.talk_key />
    </header>
    <.remote :if={!@nothing} keys={keys(@room)} volume={@room.volume}>
      <:instead_of_numbers :if={@text}>
        <.type room_id={@room.id} text={@text} sent={SentText.word(@sent, @room)} />
      </:instead_of_numbers>
      <.start_here :if={!@room.remote} room={@room} />
      <.not_taken :if={@room.remote && @not_taken} device={@not_taken} />
      <.not_taken
        :if={@text && SentText.word(@sent, @room) == :failed}
        id="text-not-taken"
        device={@text.device}
        what="text"
      />
    </.remote>
    <.message :if={@nothing} id="nothing" why={@nothing} rooms={@rooms} room={@room} />
    """
  end

  # While nothing runs in a room, no key works, and the tiles come first. A person who tries a dim key, or a
  # button that does nothing then, gets this card for some seconds (assets/js/hands.js). Its arrow points up
  # to the tiles.
  attr :room, Room, required: true

  defp start_here(assigns) do
    turning_off? = Enum.any?(assigns.room.tiles, &(&1.id == "off" and &1.state == :changing))
    assigns = assign(assigns, turning_off?: turning_off?)

    ~H"""
    <div class="over-keys">
      <p id="start-here" class="card" hidden>
        <%= if @turning_off? do %>
          <strong>This room is turning off.</strong>
        <% else %>
          <.icon name="point_up" stroke={3} class="h-10" />
          <strong>Push an activity first.</strong>
        <% end %>
      </p>
    </div>
    """
  end

  # A key or a text that worked on the screen and not in the room. The card shows for some seconds after each one, and a
  # finger goes through it to the keys, because the next press can work.
  attr :id, :string, default: "not-taken"
  attr :device, :string, required: true
  attr :what, :string, default: "key"

  defp not_taken(assigns) do
    ~H"""
    <div class="over-keys pointer-events-none">
      <p id={@id} class="card" hidden>
        <span class="rounded-md bg-red text-paper"><.icon name="cross" stroke={3} class="h-9" /></span>
        <strong>{@device} did not take that {@what}.</strong>
      </p>
    </div>
    """
  end

  defp keys(%Room{remote: nil}), do: []
  defp keys(%Room{remote: remote}), do: remote.keys

  # The parts of a remote, and the keys that each has a place for.
  @parts [
    volume: ~w(volume_up mute volume_down)a,
    arrows: ~w(back up home left ok right menu down info)a,
    channels: ~w(channel_up guide channel_down)a,
    tape: ~w(rewind play_pause fast_forward stop record)a,
    pad: ~w(digit_1 digit_2 digit_3 red digit_4 digit_5 digit_6 green
            digit_7 digit_8 digit_9 yellow list digit_0 exit blue)a
  ]

  attr :keys, :list, required: true, doc: "the keys that work now"
  attr :volume, :map, required: true
  attr :parts, :list, default: Keyword.keys(@parts)
  slot :instead_of_numbers
  slot :inner_block, doc: "what stands over the keys"

  defp remote(assigns) do
    ~H"""
    <section id="remote" class="remote">
      <.volume :if={@parts == [:volume]} keys={@keys} volume={@volume} />
      <div :if={:arrows in @parts} class="hand">
        <.volume keys={@keys} volume={@volume} />
        <div class="arrows">
          <.key :for={key <- part(:arrows)} key={key} keys={@keys} />
        </div>
        <div role="group" aria-label="Channels" class="rocker">
          <.key key={:channel_up} keys={@keys} />
          <.key key={:guide} keys={@keys}><span class="caption">CH</span>Guide</.key>
          <.key key={:channel_down} keys={@keys} />
        </div>
        <.key :for={key <- part(:tape)} key={key} keys={@keys} />
      </div>
      {render_slot(@instead_of_numbers)}
      <div :if={:pad in @parts and @instead_of_numbers == []} class="pad">
        <.key :for={key <- part(:pad)} key={key} keys={@keys} />
      </div>
      <%!-- It comes last. When it comes or goes, the browser then leaves the keys as they are, also a key
            under a finger. --%>
      {render_slot(@inner_block)}
    </section>
    """
  end

  defp part(name), do: Keyword.fetch!(@parts, name)

  attr :keys, :list, required: true
  attr :volume, :map, required: true, doc: "as in `Orac.House.Room`"

  # An Apple TV makes its television louder and quieter, and it cannot mute it. There the middle is no key. It
  # says what the two keys beside it are for, as on a classic remote.
  defp volume(assigns) do
    muted? = match?(%{muted?: true}, assigns.volume)
    no_mute? = :volume_up in assigns.keys and :mute not in assigns.keys
    assigns = assign(assigns, muted?: muted?, no_mute?: no_mute?)

    ~H"""
    <div role="group" aria-label="Volume" class="rocker">
      <.key key={:volume_up} keys={@keys} />
      <p :if={@no_mute?} id="volume-name" class="rocker-name">
        <.sound volume={@volume} muted?={@muted?} />
      </p>
      <.key
        :if={not @no_mute?}
        key={:mute}
        keys={@keys}
        label={if @muted?, do: "Sound on", else: "Mute"}
        class={@muted? && "light is-on"}
      >
        <.sound volume={@volume} muted?={@muted?} />
      </.key>
      <.key key={:volume_down} keys={@keys} />
    </div>
    """
  end

  attr :volume, :map, required: true
  attr :muted?, :boolean, required: true

  defp sound(assigns) do
    ~H"""
    <span class="sound">
      <.icon name={if @muted?, do: "muted", else: "sound"} class="h-[1lh]" />
      <span :if={@volume} id="level">{@volume.level}</span>
    </span>
    """
  end

  # ---- The rooms

  @doc "The tiles of every room, in one row for each room."
  attr :rooms, :list, required: true
  attr :room, Room, required: true, doc: "the room of the remote"
  attr :ring, :any, required: true
  attr :refused, :any, required: true

  def rooms(assigns) do
    ~H"""
    <.list :let={room} id="rooms" rooms={@rooms} room={@room} what={:tiles}>
      <.room_tiles room={room} ring={@ring} refused={@refused} />
    </.list>
    """
  end

  attr :id, :string, required: true
  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :what, :atom, required: true, doc: "`:tiles` or `:devices`"
  slot :inner_block, required: true, doc: "the tiles of a room"

  defp list(assigns) do
    ~H"""
    <.talk_key />
    <section :if={not silent?(@rooms)} id={@id} class="rows">
      <section
        :for={{room, number} <- Enum.with_index(@rooms, 1)}
        id={"room-#{room.id}"}
        class="row"
      >
        <button
          type="button"
          id={"remote-#{room.id}"}
          aria-label={"#{room.name}, the remote"}
          aria-current={room.id == @room.id && "true"}
          phx-click="room"
          phx-value-room={room.id}
          data-codes={Buttons.codes({:room, number})}
          class={[
            "room-key",
            cond do
              room.id == @room.id -> "light bg-paper text-ink"
              nothing(room, @what) -> "bg-brick/25 text-quiet"
              true -> "bg-brick/60"
            end
          ]}
        >
          <span class="line-clamp-2">{room.name}</span>
          <.button_name action={{:room, number}} />
        </button>
        <div :if={!nothing(room, @what)} class="tiles">{render_slot(@inner_block, room)}</div>
        <p
          :if={nothing(room, @what)}
          class={
            if nothing(room, @what) == :no_answer,
              do: "self-center px-2 text-[1.25rem] leading-7 text-quiet",
              else: "sr-only"
          }
        >
          {in_short(nothing(room, @what))}
        </p>
      </section>
    </section>
    <.message :if={silent?(@rooms)} id="nothing" why={:no_answer} />
    """
  end

  attr :room, Room, required: true
  attr :ring, :any, required: true
  attr :refused, :any, required: true

  defp room_tiles(assigns) do
    ~H"""
    <.tile
      :for={tile <- @room.tiles}
      id={"tile-#{@room.id}-#{tile.id}"}
      name={tile.name}
      turns_off?={tile.id == "off"}
      state={if {@room.id, tile.id} == @refused, do: :failed, else: tile.state}
      ring?={{@room.id, tile.id} == @ring}
      phx-click="push"
      phx-value-room={@room.id}
      phx-value-tile={tile.id}
    />
    """
  end

  # ---- The devices

  @doc "The devices of every room, in one row for each room."
  attr :rooms, :list, required: true
  attr :room, Room, required: true, doc: "the room of the remote"
  attr :ring, :any, required: true

  def devices(assigns) do
    ~H"""
    <.list :let={room} id="devices" rooms={@rooms} room={@room} what={:devices}>
      <.tile
        :for={device <- room.devices}
        id={"tile-#{room.id}-#{device.id}"}
        name={device.name}
        ring?={{room.id, device.id} == @ring}
        class="tile-device"
        phx-click={JS.patch(~p"/devices/#{room.id}/#{device.id}")}
      />
    </.list>
    """
  end

  @doc "One device: its remote, and above it the keys that no remote has, eg its inputs."
  attr :rooms, :list, required: true
  attr :room, Room, required: true
  attr :device, Device, required: true
  attr :has, :list, required: true, doc: "every key that the page has"
  attr :not_taken, :string, default: nil, doc: "as on the home page"

  def device(assigns) do
    parts = parts(assigns.has)
    changing? = Enum.any?(assigns.room.tiles, &(&1.state == :changing))

    # While an activity starts, the keys come in a moment.
    nothing =
      cond do
        not assigns.room.answering? -> :no_answer
        assigns.device.keys == [] and not changing? -> :device_off
        true -> nil
      end

    assigns =
      assign(assigns,
        parts: parts,
        others: assigns.has -- Enum.flat_map(parts, &part/1),
        changing?: changing?,
        nothing: nothing
      )

    ~H"""
    <header class="top-device">
      <.name_key
        to={:devices}
        label={"#{@device.name}, #{@room.name}, back to the devices"}
        button?={true}
      >
        <span class="device-name">
          <span id="device-name">{@device.name}</span>
          <span :if={not @changing?} class="device-room">{@room.name}</span>
          <.lamps :if={@changing?} class="items-center gap-1 *:size-3.5 *:rounded-[0.3125rem]" />
        </span>
      </.name_key>
      <div :if={@others != [] and !@nothing} class="others">
        <.key :for={key <- @others} key={key} keys={@device.keys} has={@has} />
      </div>
      <.talk_key />
    </header>
    <.remote :if={!@nothing} keys={@device.keys} volume={@device.volume} parts={@parts}>
      <.not_taken :if={@not_taken} device={@not_taken} />
    </.remote>
    <.message
      :if={@nothing}
      id="nothing"
      why={@nothing}
      rooms={@rooms}
      room={@room}
      device={@device}
    />
    """
  end

  # A device with arrows has the whole remote, so each key has the size and the place that a person knows, and the
  # ones that the device does not have are dim. Without arrows it needs no remote: it has its volume, eg a speaker,
  # and its other keys by their names.
  defp parts(has) do
    cond do
      :ok in has -> Keyword.keys(@parts)
      :volume_up in has -> [:volume]
      true -> []
    end
  end

  # ---- Nothing to do

  @doc """
  Over everything, while this page cannot reach the app. The browser shows it, because the app
  cannot.
  """
  def lost(assigns) do
    ~H"""
    <div
      id="lost"
      hidden
      phx-hook="SameApp"
      data-app={System.pid()}
      phx-disconnected={JS.remove_attribute("hidden")}
      phx-connected={JS.set_attribute({"hidden", ""})}
      class="fixed inset-0 z-10 bg-(--ground)"
    >
      <div class="frame">
        <.message id="lost-says" why={:no_answer} />
      </div>
    </div>
    """
  end

  # Why a person has nothing to push in a room, or `nil` when there is something. A room can be in the
  # list before its kit is set up, and it can have devices before it has an activity.
  defp nothing(%Room{tiles: [], devices: []}, _what), do: :not_set_up
  defp nothing(%Room{answering?: false}, _what), do: :no_answer
  defp nothing(%Room{tiles: []}, :tiles), do: :no_tiles
  defp nothing(%Room{devices: []}, :devices), do: :no_devices
  defp nothing(_room, _what), do: nil

  # Whether no room answers. A room without kit does not say so. While the house is silent, nobody can
  # know what such a room has.
  defp silent?(rooms) do
    with_kit = Enum.reject(rooms, &(nothing(&1, :tiles) == :not_set_up))
    with_kit != [] and not Enum.any?(with_kit, & &1.answering?)
  end

  # A room with nothing to push has a dim name, and only a screen reader hears why. One that does not answer
  # says so to everybody.
  defp in_short(:not_set_up), do: "Not set up yet"
  defp in_short(:no_answer), do: "Not answering"
  defp in_short(:no_tiles), do: "No activities yet"
  defp in_short(:no_devices), do: "No devices yet"

  # In the place of the keys.
  attr :id, :string, required: true
  attr :why, :atom, required: true
  attr :rooms, :list, default: []
  attr :room, Room, default: nil, doc: "the room that this page shows"
  attr :device, Device, default: nil, doc: "the device that this page shows"

  defp message(assigns) do
    assigns = assign(assigns, lines: in_full(assigns))

    ~H"""
    <section id={@id} class="grid min-h-0 flex-1 place-content-center px-6 text-center">
      <h1 class="in-turn font-display text-[1.75rem] leading-9 text-balance text-quiet">
        <span :for={line <- @lines}>{line}</span>
      </h1>
    </section>
    """
  end

  # The page has lost the app, or the app has lost the house. Most such gaps are short, so the second line comes only after
  # a moment (`.in-turn` in assets/css/app.css).
  #
  # A name can be anything, eg "The Den" or "Emma's Room". So a sentence puts nothing in front of it.
  defp in_full(%{why: :no_answer, rooms: rooms, room: room}) do
    if room == nil or silent?(rooms),
      do: ["Reconnecting…", "The connection is down."],
      else: ["#{room.name} is not answering."]
  end

  defp in_full(%{why: :not_set_up, room: room}),
    do: ["#{room.name} is not set up yet."]

  defp in_full(%{why: :no_tiles, room: room}),
    do: ["#{room.name} has no activities yet."]

  defp in_full(%{why: :device_off, device: device}) do
    ["#{device.name} is off, or not answering."]
  end
end
