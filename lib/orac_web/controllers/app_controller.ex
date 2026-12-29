defmodule OracWeb.AppController do
  @moduledoc """
  What the native app (native/apple) asks for without a page. Each of its requests has the header `x-orac-app`. A page in the
  app asks too which house answers, before it opens its link (assets/js/link.js).

  No web site from outside can send that header here. The browser first asks Orac if it may, and Orac never says yes. So
  only a program at home gets an answer.

  The app asks which house this is, with its keys (`house/2`). It pushes a key (`push_key/2`), brings what a person says to
  Siri (`ask/2`), asks the house to trust a phone (`trust/2`), and brings an order that such a phone has signed
  (`carry_out/2`). Each request but the first names the house that it is for, and in another house it does nothing. The app
  sends them all from `native/apple/Orac/Shared/Door.swift`. A phone can have an older app than this Orac. So an answer can
  get a new field, but no field gets another meaning.
  """
  use OracWeb, :controller

  alias Orac.{Cameras, Files, House, Phones, Voice}
  alias OracWeb.{AppCameras, AppKeys, Siri, ThisHouse}

  require Logger

  plug :only_for_the_app

  # How long a push waits until the thing has done it, in milliseconds. A lamp needs a part of a second.
  @waits :timer.seconds(2)

  # How often an open answer has a line, in milliseconds. After 12 seconds without one, the app takes Orac for gone. Orac sees
  # that the app has gone at the second line after that, because the network still takes the first one.
  @beat :timer.seconds(2)

  # How long a person who asks Siri waits for the answer, in milliseconds. iOS gives the app 30 seconds for all of it.
  @answers_within :timer.seconds(25)

  # Of a conversation, in bytes. The app takes a UUID.
  @longest_name 64

  @asked %{"words" => :words, "yes" => :yes, "no" => :no}

  @doc """
  Which house this is, and the keys of each of its rooms (`OracWeb.AppKeys`).

  The app also asks this of each computer that has a Home Assistant, to find Orac.
  """
  def house(conn, _nothing) do
    rooms = conn |> its_house() |> House.rooms() |> AppKeys.of_rooms()
    json(conn, Map.put(ThisHouse.about(), :rooms, rooms))
  end

  @doc """
  A push on one of these keys. `house` and `id` say which one. `turn` is `on` or `off`, or it is not there
  (`t:OracWeb.AppKeys.turn/0`).

  `by` is who does it: the `hand` of a person, or `siri` (`OracWeb.Siri`). For Siri, the answer also has what it `says`. When
  that is a question, the answer has `asks`. After a yes of the person, the push comes once more, with the question as `yes`.

  A camera is no key, and Siri has none. For the hand of a person, and with no `turn`, the answer `signs` has what their `phone`
  has to sign (`OracWeb.AppCameras`), and `carry_out/2` does it.
  """
  def push_key(conn, %{"turn" => "on"} = push), do: push_key(conn, push, :power_on)
  def push_key(conn, %{"turn" => "off"} = push), do: push_key(conn, push, :power_off)
  def push_key(conn, push) when not is_map_key(push, "turn"), do: push_key(conn, push, nil)

  defp push_key(conn, %{"house" => house, "id" => id, "by" => "hand"} = push, turn) do
    answer(conn, house, fn its_house, waits ->
      with {:error, :gone} when turn == nil <- AppKeys.push(id, turn, its_house, waits),
           do: AppCameras.order(id, push["phone"], home(conn))
    end)
  end

  defp push_key(conn, %{"house" => house, "id" => id, "by" => "siri"} = push, turn),
    do: answer(conn, house, &Siri.push(id, turn, push["yes"], &1, &2))

  defp answer(conn, house, push) do
    case in_this(house, fn -> push.(its_house(conn), Map.get(conn.assigns, :waits, @waits)) end) do
      {:ok, key} -> json(conn, key)
      {:asks, key} -> json(conn, Map.put(key, :asks, true))
      {:signs, order} -> json(conn, %{signs: order})
      {:error, {:phone, about}} -> refuse(conn, Map.put(about, :error, :phone))
      {:error, :gone} -> send_resp(conn, :not_found, "This house has no such button.\n")
      {:error, :no_switch} -> send_resp(conn, :bad_request, "This button has no on and off.\n")
    end
  end

  @doc """
  What a person asks of Orac through Siri (`Orac.Voice.Siri`). `talk` is the name of their conversation. With it comes one of these: the
  `words` of Siri, or the person's own `yes` or `no`, each with the question to which it belongs.

  The answer has what Siri `says`. With `asks`, that ends with a question, and nothing of it has happened yet. With `failed`, it did not
  work.
  """
  def ask(conn, %{"house" => house, "talk" => talk} = asked)
      when is_binary(talk) and byte_size(talk) in 1..@longest_name do
    case asked |> Map.take(Map.keys(@asked)) |> Map.to_list() do
      [{what, text}] when is_binary(text) -> ask(conn, house, talk, {@asked[what], text})
      _none_or_several -> nothing_asked(conn)
    end
  end

  # An exception would have the words of the person in it.
  def ask(conn, _another_body), do: nothing_asked(conn)

  defp ask(conn, house, talk, asked) do
    home = home(conn)

    case in_this(house, fn -> Voice.Siri.ask(talk, asked, home, home.within) end) do
      {:says, words} -> json(conn, %{says: words})
      {:asks, words} -> json(conn, %{says: words, asks: true})
      {:trouble, words} -> json(conn, %{says: words, failed: true})
      {:error, :gone} -> send_resp(conn, :not_found, "This is another house.\n")
    end
  end

  defp nothing_asked(conn),
    do: send_resp(conn, :bad_request, "This has no words, or no answer to a question.\n")

  @doc """
  A phone that has read a code of an administrator wants this house to trust it (`Orac.Phones.trust/3`). It gets the id that it
  has on the list. When it gets an `error`, the app knows the words for it.
  """
  def trust(conn, %{"house" => house} = request) do
    case in_this(house, fn -> Phones.trust(house, request, home(conn).phones) end) do
      {:ok, id} -> json(conn, %{phone: id})
      {:error, :gone} -> send_resp(conn, :not_found, "This is another house.\n")
      {:error, :not_kept} -> conn |> put_status(:service_unavailable) |> json(%{error: "kept"})
      {:error, why} -> refuse(conn, %{error: why})
    end
  end

  @doc """
  A phone that this house trusts has signed what `push_key/2` gave it (`Orac.Phones.accept/3`). `with` is the text that belongs
  to it, eg the one that asks for the picture of a camera.

  The answer comes in lines, each with some JSON or empty (`OracWeb.AppCameras`). It can stay open for a long time, and it ends
  when the app has gone.
  """
  def carry_out(conn, %{"house" => house} = signed) do
    home = home(conn)

    with {:ok, order, phone} <-
           in_this(house, fn -> Phones.accept(house, signed, home.phones) end),
         {:ok, lines} <- AppCameras.carry_out(order, signed["with"], phone, home) do
      send_lines(conn, lines)
    else
      {:error, :gone} -> send_resp(conn, :not_found, "This house has no such thing.\n")
      {:error, :no_offer} -> refuse_offer(conn)
      {:error, :no_answer} -> conn |> put_status(:service_unavailable) |> json(%{error: "camera"})
      {:error, why} -> refuse(conn, %{error: why})
    end
  end

  defp send_lines(conn, lines) do
    conn =
      conn
      |> put_resp_content_type("application/x-ndjson")
      |> put_resp_header("cache-control", "no-store")
      |> send_chunked(:ok)

    Enum.reduce_while(lines, conn, fn line, conn ->
      case chunk(conn, line) do
        {:ok, conn} -> {:cont, conn}
        {:error, _the_app_has_gone} -> {:halt, conn}
      end
    end)
  end

  defp refuse(conn, about), do: conn |> put_status(:forbidden) |> json(about)

  # The app says only "Not answering." then, as for a camera with no power. An offer has addresses of the home in it, so the log
  # has nothing of it.
  defp refuse_offer(conn) do
    Logger.warning(
      "Orac has refused the offer of a phone for the picture of a camera. Its form is not the one that Orac knows."
    )

    send_resp(conn, :bad_request, "A picture needs an offer.\n")
  end

  # On the network of a second house, its Orac can have the address that this one has here. What is for that house does nothing
  # in this one, also when both have a kitchen with a lamp.
  defp in_this(house, act),
    do: if(house == ThisHouse.about().id, do: act.(), else: {:error, :gone})

  # A test gives its own house.
  defp its_house(conn), do: Map.get(conn.assigns, :house, House.Server)

  # The same for its phones, its cameras, its files and its alarms.
  defp home(conn) do
    Map.merge(
      %{
        house: its_house(conn),
        phones: Phones.Server,
        channel: &Cameras.channel/2,
        look: &Cameras.look/3,
        beat: @beat,
        files: Files.Server,
        alarms: [],
        within: @answers_within
      },
      Map.take(conn.assigns, [:phones, :channel, :look, :beat, :files, :alarms, :within])
    )
  end

  defp only_for_the_app(conn, _options) do
    case get_req_header(conn, "x-orac-app") do
      [_version] -> conn
      _none -> conn |> send_resp(:forbidden, "Only the app of Orac asks here.\n") |> halt()
    end
  end
end
