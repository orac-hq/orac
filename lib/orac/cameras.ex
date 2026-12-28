defmodule Orac.Cameras do
  @moduledoc """
  The pictures of the cameras. They are for Orac's app alone, on a phone that the house trusts.

  Only `OracWeb.AppCameras` calls this, and it calls `look/3` only after the signature of the phone is checked
  (`Orac.Phones`). So a page in a browser, Claude and Siri get no picture. `channel/2` comes before the signature, because the
  phone needs its answer to make the offer that it signs. It gives no picture.

  A picture comes by WebRTC. The phone makes an offer, and the computer that has the camera answers it, through Home Assistant. After
  that, the picture goes straight from that computer to the phone, and it is encrypted at home too. Orac only passes the words before it
  on. It never has a picture, and it never asks for the address of one.

  The app names a camera by the id of its file, eg `"home/porch/front-door"`. So it gets no camera that has no file, and nothing that is
  no camera.
  """

  alias Orac.Cameras.Picture
  alias Orac.House

  @type message ::
          {:answer, sdp :: String.t()}
          | {:candidate, map()}
          | :made_up
          | :no_picture
          | :over

  @doc """
  The name of the data channel that the offer for this camera needs, or `nil`. Most cameras need none. When nobody answers, it is `nil`
  too, and `look/3` then says what is wrong.
  """
  @spec channel(id :: String.t(), house :: GenServer.server()) ::
          {:ok, String.t() | nil} | {:error, :gone}
  def channel(id, house \\ House.Server) do
    with {:ok, %{entity: entity, link: {module, link}}} <- House.Server.camera(house, id) do
      case module.ask(link, "camera/webrtc/get_client_config", %{entity_id: entity}) do
        {:ok, %{"dataChannel" => "" <> name}} -> {:ok, name}
        _it_needs_none -> {:ok, nil}
      end
    end
  end

  @doc """
  Asks for the picture of a camera, with the offer of a phone. From then on, the process that calls this gets `{:camera, ref, message}`:

  - `{:answer, sdp}`: the answer for the phone. It comes once.
  - `{:candidate, candidate}`: a way to the computer that has the camera, as Home Assistant gives it. There can be several, and one can
    come before the answer.
  - `:made_up`: this is the made-up house, and its cameras have no picture. Nothing comes after it.
  - `:no_picture`: the camera gives none, or nobody has answered for 30 seconds. Nothing comes after it.
  - `:over`: there is no connection to Home Assistant any more. Nothing comes after it either.

  The picture belongs to that process. When it ends, all of the picture ends at Home Assistant too. But the computer that has the camera
  can go on until the phone closes its side.
  """
  @spec look(id :: String.t(), offer :: String.t(), house :: GenServer.server()) ::
          {:ok, reference()} | {:error, :gone | :no_answer}
  def look(id, offer, house \\ House.Server) do
    case House.Server.camera(house, id) do
      {:ok, %{answers?: false}} -> {:error, :no_answer}
      {:ok, camera} -> look_at(camera, offer, house)
      {:error, :gone} -> {:error, :gone}
    end
  end

  defp look_at(%{entity: entity, link: {module, link}}, offer, house) do
    ref = make_ref()

    case module.address(link) do
      {:ok, address} ->
        look = %{looker: self(), ref: ref, house: house, entity: entity, offer: offer}
        {:ok, _picture} = look |> Map.put(:address, address) |> Picture.start()
        {:ok, ref}

      :made_up ->
        send(self(), {:camera, ref, :made_up})
        {:ok, ref}

      {:error, :down} ->
        {:error, :no_answer}
    end
  end
end
