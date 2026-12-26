defmodule OracWeb.AppCameras do
  @moduledoc """
  What a person does with a camera in the native app (native/apple).

  Each push there is an order, and only a phone that the house trusts can sign it (`Orac.Phones`):

  - `look <id>` shows the picture until the person leaves the page of the camera.
  - `alert-on <id>` and `alert-off <id>` turn the alert on motion on and off.

  The picture itself does not come through Orac. Only what the phone and the other end say to find each other passes here. It
  has addresses of the home in it, so nothing of it goes into the log.

  A page in any other browser looks as if the house had no cameras (`shows?/1`).
  """

  alias Orac.{House, Phones}
  alias Orac.House.{Device, Room}
  alias OracWeb.{AppKeys, Offer, ThisHouse}

  @typedoc """
  The processes of this house, and what `Orac.Cameras` does. An empty line comes when nothing else has come for the time
  `beat`, in milliseconds.
  """
  @type home :: %{
          house: GenServer.name(),
          phones: GenServer.server(),
          channel: (id :: String.t(), GenServer.name() ->
                      {:ok, String.t() | nil} | {:error, :gone}),
          look: (id :: String.t(), offer :: String.t(), GenServer.name() ->
                   {:ok, reference()} | {:error, :gone | :no_answer}),
          alert: (id :: String.t(), :on | :off, GenServer.name() ->
                    {:ok, Device.state()} | {:error, :gone}),
          beat: pos_integer()
        }

  # For one phone, eg with a camera in each window of an iPad. The picture of a phone that has lost the Wi-Fi counts too, because
  # Orac can need some minutes to see that nobody reads it any more.
  @most_pictures 8

  @doc "Keeps the list of the open pictures, by the id of their phone."
  @spec child_spec(term()) :: Supervisor.child_spec()
  def child_spec(_nothing), do: Registry.child_spec(keys: :duplicate, name: __MODULE__)

  @doc "How many pictures one phone can have at the same time. A further one ends the oldest."
  @spec most_pictures() :: pos_integer()
  def most_pictures, do: @most_pictures

  @doc """
  Whether this page is in an app that has a page for a camera. The app says so at the end of the name of its browser, eg
  `Orac (camera)`, because Orac has to know it before it draws the first tile.

  Everybody can say that. It gives them a tile, and the picture still needs a phone that the house trusts.
  """
  @spec shows?(Plug.Conn.t()) :: boolean()
  def shows?(conn) do
    with [browser] <- Plug.Conn.get_req_header(conn, "user-agent"),
         [_all, has] <- Regex.run(~r/ Orac \(([^)]*)\)/, browser) do
      "camera" in String.split(has, "; ")
    else
      _not_the_app -> false
    end
  end

  @doc "Whether the house has a camera."
  @spec any?(GenServer.name()) :: boolean()
  def any?(house), do: house |> House.rooms_with_cameras() |> cameras() != %{}

  # What each camera is called, by its id.
  defp cameras(rooms) do
    for %Room{name: room, devices: devices} <- rooms,
        %Device{id: id, name: name, push: :looks} <- devices,
        into: %{},
        do: {id, %{name: name, room: room}}
  end

  @doc """
  What the phone signs for a push on this camera, with the number that makes it work once. With a turn, the push is for the
  alert.

  To a phone that the house does not trust, it still says what the camera is called. The name is on the tile too.
  """
  @spec order(id :: String.t(), AppKeys.turn(), phone :: term(), home()) ::
          {:signs, map()} | {:error, :gone | {:phone, %{name: String.t(), room: String.t()}}}
  def order(id, turn, phone, %{house: house} = home) do
    with {:ok, about} <- find(id, House.rooms_with_cameras(house)),
         order = verb(turn) <> " " <> id,
         {:ok, number} <- number(phone, order, about, home),
         {:ok, channel} <- channel(turn, id, home) do
      signs = Map.merge(about, %{number: number, order: order})
      {:signs, if(channel, do: Map.put(signs, :channel, channel), else: signs)}
    end
  end

  defp verb(nil), do: "look"
  defp verb(:power_on), do: "alert-on"
  defp verb(:power_off), do: "alert-off"

  defp find(id, rooms),
    do: with(:error <- rooms |> cameras() |> Map.fetch(id), do: {:error, :gone})

  defp number(phone, order, about, %{phones: phones}) do
    with {:error, :phone} <-
           Phones.number(ThisHouse.about().id, phone, order, about.name, phones),
         do: {:error, {:phone, about}}
  end

  # Only the offer for a picture needs it, and not for each camera.
  defp channel(nil, id, %{channel: channel, house: house}), do: channel.(id, house)
  defp channel(_turn, _id, _home), do: {:ok, nil}

  @doc """
  Does what the phone with this id has signed. `offer` is the text with which it asks for a picture (`OracWeb.Offer`).

  It gives the lines of the answer. Those of a picture go on until the picture ends, and the picture ends when nobody reads
  them any more. It also ends when an administrator removes the phone, or takes the file of the camera away, and when the phone
  opens too many others (`most_pictures/0`). An empty line says that Orac is still there. The process that calls this has to read
  them.

  With `:phone`, an administrator has removed the phone in this moment.
  """
  @spec carry_out(order :: String.t(), offer :: term(), phone :: String.t(), home()) ::
          {:ok, Enumerable.t()} | {:error, :gone | :no_answer | :no_offer | :phone}
  def carry_out("look " <> id, offer, phone, home) do
    if Offer.only_receives?(offer),
      do: look(id, offer, phone, home),
      else: {:error, :no_offer}
  end

  def carry_out("alert-on " <> id, _nothing, _phone, home), do: turn(id, :on, home)
  def carry_out("alert-off " <> id, _nothing, _phone, home), do: turn(id, :off, home)

  defp turn(id, turn, %{alert: alert, house: house}),
    do: with({:ok, state} <- alert.(id, turn, house), do: {:ok, [line({:alert, state})]})

  # The web server keeps the process of a request for the next one of the same phone. So each picture has a process of its own,
  # and ends together with it.
  defp look(id, offer, phone, home) do
    reader = self()

    %Task{pid: pid, ref: ref} =
      picture = Task.async(fn -> show(id, offer, phone, home, reader) end)

    receive do
      {^pid, :open} ->
        {:ok, Stream.resource(fn -> picture end, &next(&1, home.beat), &leave/1)}

      {^ref, {:error, why}} ->
        leave(picture)
        {:error, why}

      {:DOWN, ^ref, :process, ^pid, _why} ->
        {:error, :no_answer}
    end
  end

  defp next(%Task{pid: pid, ref: ref} = picture, beat) do
    receive do
      {^pid, line} -> {[line], picture}
      {^ref, _it_is_over} -> {:halt, picture}
      {:DOWN, ^ref, :process, ^pid, _why} -> {:halt, picture}
    after
      beat -> {["\n"], picture}
    end
  end

  defp leave(%Task{pid: pid, ref: ref}) do
    Process.demonitor(ref, [:flush])
    Process.unlink(pid)
    Process.exit(pid, :shutdown)
  end

  # ---- In the process of the picture

  defp show(id, offer, phone, %{house: house, phones: phones} = home, reader) do
    :ok = Phones.subscribe(phones)
    :ok = House.subscribe_with_cameras(house)

    with :ok <- trusted(phone, phones),
         {:ok, camera} <- home.look.(id, offer, house) do
      end_the_oldest(phone)
      send(reader, {self(), :open})
      pass_on(%{camera: camera, id: id, phone: phone, phones: phones, reader: reader})
    end
  end

  defp trusted(phone, phones),
    do: if(Enum.any?(Phones.all(phones), &(&1.id == phone)), do: :ok, else: {:error, :phone})

  # This picture is the newest one of its phone.
  defp end_the_oldest(phone) do
    {:ok, _list} = Registry.register(__MODULE__, phone, System.unique_integer([:monotonic]))

    pictures =
      Enum.sort_by(Registry.lookup(__MODULE__, phone), fn {_picture, number} -> number end)

    for {picture, _number} <- Enum.drop(pictures, -@most_pictures), do: send(picture, :too_many)
  end

  defp pass_on(%{camera: camera, reader: reader} = picture) do
    receive do
      {:camera, ^camera, :over} ->
        :over

      {:camera, ^camera, :no_picture} ->
        send(reader, {self(), line(:no_picture)})

      {:camera, ^camera, said} ->
        send(reader, {self(), line(said)})
        pass_on(picture)

      :phones_changed ->
        with :ok <- trusted(picture.phone, picture.phones), do: pass_on(picture)

      {:rooms, rooms} ->
        with {:ok, _about} <- find(picture.id, rooms), do: pass_on(picture)

      :too_many ->
        :over
    end
  end

  defp line(said), do: [said |> words() |> Jason.encode_to_iodata!(), ?\n]

  defp words({:alert, state}), do: %{alert: state}
  defp words({:answer, answer}), do: %{answer: answer}
  defp words({:candidate, candidate}), do: %{candidate: candidate}
  defp words(:made_up), do: %{"made-up": true}
  defp words(:no_picture), do: %{error: "camera"}
end
