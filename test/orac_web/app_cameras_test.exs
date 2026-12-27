defmodule OracWeb.AppCamerasTest do
  use OracWeb.ConnCase, async: true

  import ExUnit.CaptureLog

  alias Orac.{House, Phones, TestCameras, TestPhone}
  alias Orac.HomeAssistantServer, as: HomeAssistant
  alias OracWeb.{AppCameras, AppController, TestHouse, TestPhones, ThisHouse}

  @moduletag :tmp_dir
  @moduletag :capture_log

  @camera "home/the-attic/front-door"
  @administrator %{id: "anna", administrator?: true}
  # The least that an offer needs (`OracWeb.Offer`).
  @offer "v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 96\r\na=recvonly\r\n"

  # The connection of an app that has gone.
  defmodule Gone do
    def send_chunked(state, _status, _headers), do: {:ok, nil, state}
    def chunk(_state, _line), do: {:error, :closed}
  end

  # The test is the camera. It hears what a phone wants of it, and says what comes back.
  setup %{conn: conn, test: test, tmp_dir: folder} do
    phones = TestPhones.start(test, folder)
    phone = TestPhone.new()
    me = self()
    picture = make_ref()

    look = fn id, offer, _house ->
      send(me, {:look, self(), id, offer})
      {:ok, picture}
    end

    home = %{
      house: test |> TestHouse.start() |> TestHouse.with_a_camera(),
      phones: phones,
      channel: fn @camera, _house -> {:ok, nil} end,
      look: look,
      beat: :timer.minutes(1)
    }

    id = TestPhones.trusted(phones, "Anna's iPhone", phone)
    %{conn: conn, home: home, camera: @camera, picture: picture, phone: phone, id: id}
  end

  # In each other test, the test is the camera. Here Orac asks Home Assistant for its picture, as it does at home.
  test "success: a push goes all the way to Home Assistant, and the words of the camera come back",
       context do
    house =
      TestCameras.start(:"the cameras of #{context.test}", lists: %{"channel" => "a-channel"})

    home = context.home |> Map.drop([:channel, :look]) |> Map.put(:house, house)
    context = %{context | home: home, camera: TestCameras.door()}
    pushed = context |> wants(phone: context.id) |> json_response(200)
    assert %{"signs" => %{"name" => "Door", "channel" => "a-channel"}} = pushed

    answer = look_later(context)
    assert_receive {:offer, session, %{"id" => id} = asked}
    assert %{"entity_id" => "camera.hut_door", "offer" => @offer} = asked
    HomeAssistant.say(session, id, %{type: "answer", answer: "v=0\r\n"})
    HomeAssistant.close(session)
    assert answer |> Task.await() |> lines() == [%{"answer" => "v=0\r\n"}]
  end

  describe "the rooms for a page" do
    test "success: in an app with a page for a camera, they are as the house has them", %{
      home: %{house: house}
    } do
      assert AppCameras.rooms(house, true) == House.rooms_with_cameras(house)
    end

    # `Orac.House.rooms/1` has no camera at all.
    test "invariant: each other page gets its name, and beside that what a house with no camera has",
         %{home: %{house: house}} do
      rooms = AppCameras.rooms(house, false)
      assert names(rooms) == [camera: "Front Door"]
      assert Enum.map(rooms, &without_names/1) == House.rooms(house)
    end

    test "success: the word that a file has for it comes before its name",
         %{home: %{house: house}} do
      files = %{
        "home/The Attic/front-door.device" => "type: camera\nentity: camera.front_door",
        "home/The Attic/The Attic.orac" => "Watch TV\n[Street](Front Door), ..."
      }

      TestHouse.change_files(house, &Map.merge(&1, files))
      assert house |> AppCameras.rooms(false) |> names() == [camera: "Street"]
    end

    defp names(rooms),
      do: for(%{panel: %{rows: rows}} <- rooms, row <- rows, {:camera, _} = name <- row, do: name)

    defp without_names(%{panel: panel} = room) do
      rows = for row <- panel.rows, do: Enum.reject(row, &match?({:camera, _name}, &1))
      %{room | panel: %{panel | rows: rows}}
    end
  end

  describe "a push on a camera" do
    test "success: a phone on the list hears what it has to sign", context do
      assert %{"signs" => signs} = context |> wants(phone: context.id) |> json_response(200)

      assert %{
               "number" => <<_::binary-size(22)>>,
               "order" => "look " <> @camera,
               "name" => "Front Door",
               "room" => "The Attic"
             } = signs

      refute is_map_key(signs, "channel")
    end

    test "success: it hears of the channel that the offer for some cameras needs", context do
      context = says(context, :channel, fn @camera, _house -> {:ok, "a-channel"} end)

      assert %{"signs" => %{"channel" => "a-channel"}} =
               context |> wants(phone: context.id) |> json_response(200)
    end

    test "failure: a camera has no on and off", context do
      for turn <- ["on", "off"],
          do: assert(context |> wants(phone: context.id, turn: turn) |> response(404))
    end

    test "failure: any other phone hears that the house does not trust it, and still the name",
         context do
      for phone <- [nil, "none", 7] do
        assert context |> wants(phone: phone) |> json_response(403) ==
                 %{"error" => "phone", "name" => "Front Door", "room" => "The Attic"}
      end
    end

    test "failure: Siri has no camera", context do
      assert context |> wants(by: "siri", phone: context.id) |> response(404)
    end

    test "failure: what is no camera needs no signature", context do
      assert context |> wants(id: "home/the-attic/box", phone: context.id) |> response(404)
      assert context |> wants(id: 7, phone: context.id) |> response(404)
    end
  end

  describe "the picture of a camera" do
    test "success: the phone gets each word of the camera in a line of its own, until it is over",
         context do
      answer = look_later(context)
      assert_receive {:look, camera, @camera, @offer}

      address = %{"candidate" => "candidate:1 1 udp", "sdpMid" => "0", "sdpMLineIndex" => 0}

      for said <- [{:answer, "v=0\r\n"}, {:candidate, address}, :over],
          do: send(camera, {:camera, context.picture, said})

      answer = Task.await(answer)
      assert get_resp_header(answer, "content-type") == ["application/x-ndjson; charset=utf-8"]

      assert lines(answer) == [%{"answer" => "v=0\r\n"}, %{"candidate" => address}]
    end

    test "success: the made-up house has a picture that the app draws", context do
      answer = look_later(context)
      assert_receive {:look, camera, _id, _offer}
      for said <- [:made_up, :over], do: send(camera, {:camera, context.picture, said})
      assert answer |> Task.await() |> lines() == [%{"made-up" => true}]
    end

    test "failure: when the camera has none, the answer says so and ends", context do
      answer = look_later(context)
      assert_receive {:look, camera, _id, _offer}
      send(camera, {:camera, context.picture, :no_picture})
      assert answer |> Task.await() |> lines() == [%{"error" => "camera"}]
    end

    test "success: an empty line says that Orac is still there", context do
      {:ok, lines} = open(put_in(context.home.beat, 1))
      assert Enum.take(lines, 2) == ["\n", "\n"]
    end

    test "invariant: it is over when the app has gone", context do
      context = put_in(context.home.beat, 1)
      signed = signed(context)

      request =
        Task.async(fn ->
          %{request(context) | params: signed, adapter: {Gone, nil}}
          |> AppController.call(:carry_out)
        end)

      assert_receive {:look, camera, _id, _offer}
      over = Process.monitor(camera)
      assert %{state: :chunked} = Task.await(request)
      assert_receive {:DOWN, ^over, :process, _pid, _why}
    end

    test "invariant: it is over when nobody reads it any more", context do
      {:ok, lines} = open(put_in(context.home.beat, 1))
      assert_received {:look, camera, _id, _offer}
      over = Process.monitor(camera)
      assert ["\n"] = Enum.take(lines, 1)
      # With another reason, the log would call the end of each picture a crash.
      assert_receive {:DOWN, ^over, :process, _pid, :shutdown}
    end

    test "invariant: it is over when the process of the request ends", context do
      request = spawn(fn -> context |> open() |> elem(1) |> Stream.run() end)
      assert_receive {:look, camera, _id, _offer}
      over = Process.monitor(camera)
      Process.exit(request, :kill)
      assert_receive {:DOWN, ^over, :process, _pid, _why}
    end

    test "invariant: it is over when an administrator removes the phone, and no other one is",
         %{home: %{phones: phones}} = context do
      other = TestPhones.trusted(phones, "Ben's iPhone")
      {:ok, lines} = open(context)
      assert_received {:look, camera, _id, _offer}
      :ok = Phones.remove(@administrator, other, phones)
      send(camera, {:camera, context.picture, {:answer, "v=0\r\n"}})

      read =
        for line <- lines do
          :ok = Phones.remove(@administrator, context.id, phones)
          Jason.decode!(line)
        end

      assert read == [%{"answer" => "v=0\r\n"}]
    end

    test "invariant: it is over when an administrator takes the file of the camera away",
         %{home: %{house: house}} = context do
      {:ok, lines} = open(context)
      assert_received {:look, camera, _id, _offer}
      # A change of something else in the house does not end it.
      TestHouse.runs(house, "home/the-attic", "Watch TV")
      send(camera, {:camera, context.picture, {:answer, "v=0\r\n"}})

      read =
        for line <- lines do
          TestHouse.change_files(house, &Map.delete(&1, "home/The Attic/front-door.device"))
          Jason.decode!(line)
        end

      assert read == [%{"answer" => "v=0\r\n"}]
    end

    test "invariant: a phone with too many of them loses the oldest, and no other phone loses one",
         %{home: %{phones: phones}} = context do
      context = put_in(context.home.beat, 1)
      other = %{context | id: TestPhones.trusted(phones, "Ben's iPhone")}
      as_many_as_it_can = List.duplicate(context, AppCameras.most_pictures())

      [oldest | the_others] =
        for one <- as_many_as_it_can ++ [other, context] do
          {:ok, lines} = open(one)
          assert_received {:look, camera, _id, _offer}
          {lines, Process.monitor(camera)}
        end

      {_lines, over} = oldest
      assert_receive {:DOWN, ^over, :process, _pid, :normal}
      # An empty line says that the picture is still there.
      for {lines, _monitor} <- the_others, do: assert(Enum.take(lines, 1) == ["\n"])
    end

    test "failure: a phone that an administrator removes in this moment gets none", context do
      assert open(%{context | id: "removed"}) == {:error, :phone}
      refute_received {:look, _camera, _id, _offer}
    end

    test "failure: Home Assistant does not answer", context do
      context = says(context, :look, fn @camera, _offer, _house -> {:error, :no_answer} end)
      assert context |> look() |> json_response(503) == %{"error" => "camera"}
    end

    test "failure: the camera is gone", context do
      context = says(context, :look, fn @camera, _offer, _house -> {:error, :gone} end)
      assert context |> look() |> response(404)
    end

    test "failure: with no offer, there is none", context do
      for no_offer <- [nil, "an offer"], do: assert(context |> look(no_offer) |> response(400))
      refute_received {:look, _camera, _id, _offer}
    end

    test "failure: a phone that could also send something to the camera gets none", context do
      offer = String.replace(@offer, "recvonly", "sendrecv")
      assert context |> look(offer) |> response(400)
      refute_received {:look, _camera, _id, _offer}
    end

    test "invariant: the log says that Orac has refused an offer, and nothing of what is in it",
         context do
      log = capture_log(fn -> look(context, "m=video 9 an-address-at-home") end)
      assert log =~ "Orac has refused the offer of a phone for the picture of a camera."
      refute log =~ "an-address-at-home"
    end
  end

  describe "an order that Orac does not take" do
    test "failure: a number works once", context do
      answer = signed(context)
      picture = Task.async(fn -> send_answer(answer, context) end)
      assert_receive {:look, camera, _id, _offer}
      send(camera, {:camera, context.picture, :over})
      assert picture |> Task.await() |> response(200)
      assert answer |> send_answer(context) |> json_response(403) == %{"error" => "number"}
    end

    test "failure: with another offer, the signature does not fit", context do
      answer = context |> signed() |> Map.put("with", @offer <> "a=mid:0\r\n")
      assert answer |> send_answer(context) |> json_response(403) == %{"error" => "signature"}
      refute_received {:look, _camera, _id, _offer}
    end

    test "failure: one for another house does nothing in this one", context do
      answer = context |> signed() |> Map.put("house", "another-house")
      assert answer |> send_answer(context) |> response(404)
      refute_received {:look, _camera, _id, _offer}
    end

    # It has all that the app sends, and only the header is missing.
    test "failure: a web site gets no answer", context do
      context = says(context, :look, fn _id, _offer, _house -> {:error, :no_answer} end)
      signed = context |> signed() |> Jason.encode!()
      asks = context |> request() |> delete_req_header("x-orac-app")
      answer = post(asks, ~p"/app/answer", signed)
      assert response(answer, 403) == "Only the app of Orac asks here.\n"
    end
  end

  defp says(context, what, answer), do: put_in(context.home[what], answer)

  defp wants(context, push) do
    %{by: "hand", house: ThisHouse.about().id, id: context.camera}
    |> Map.merge(Map.new(push))
    |> send_to(~p"/app/push", context)
  end

  # What the phone sends after a push, with its signature.
  defp signed(context, offer \\ @offer) do
    %{"signs" => signs} = context |> wants(phone: context.id) |> json_response(200)
    order = Map.new(["number", "order", "name"], &{String.to_existing_atom(&1), signs[&1]})
    TestPhone.answer(context.phone, Map.put(order, :house, ThisHouse.about().id), offer)
  end

  defp send_answer(answer, context), do: send_to(answer, ~p"/app/answer", context)

  defp look(context, offer \\ @offer),
    do: context |> signed(offer) |> send_answer(context)

  defp look_later(context), do: Task.async(fn -> look(context) end)

  # The same with no request, for what only the process that reads it can see.
  defp open(%{home: home, id: phone}),
    do: AppCameras.carry_out("look " <> @camera, @offer, phone, home)

  defp send_to(words, door, context),
    do: context |> request() |> post(door, Jason.encode!(words))

  defp request(%{conn: conn, home: home}) do
    conn
    |> put_req_header("x-orac-app", "1.0")
    |> put_req_header("content-type", "application/json")
    |> merge_assigns(Map.to_list(home))
  end

  defp lines(answer),
    do:
      for(
        line <- answer |> response(200) |> String.split("\n", trim: true),
        do: Jason.decode!(line)
      )
end
