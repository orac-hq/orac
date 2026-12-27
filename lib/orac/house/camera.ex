defmodule Orac.House.Camera do
  @moduledoc """
  A camera of the house.

  It goes neither on nor off, and it has no key and no panel. A push on its tile shows its picture, and only Orac's app can do that, on
  a phone that the house trusts (`Orac.Phones`). So a page in a browser has only the name of a camera, and Claude and Siri know of
  none, as `Orac.House.rooms_with_cameras/1` says.
  """

  alias Orac.{Files, House}
  alias Orac.House.Heard

  @enforce_keys [:id, :folder, :name, :is, :entity]
  defstruct [:id, :folder, :name, :is, :entity]

  @type t :: %__MODULE__{
          id: String.t(),
          folder: String.t(),
          name: String.t(),
          is: [String.t()],
          entity: String.t()
        }

  @doc "The cameras among these devices."
  @spec all([Files.Device.t()]) :: [t()]
  def all(devices) do
    for %{entities: ["camera." <> _id = entity], type: %{can: can, is: is}} = device <- devices,
        "picture" in can do
      %__MODULE__{
        id: device.id,
        folder: device.folder,
        name: device.name,
        is: is,
        entity: entity
      }
    end
  end

  @doc "The camera as a screen shows it. `known` is what the house knows now, and it has heard of the camera."
  @spec device(t(), House.State.t()) :: House.Device.t()
  def device(camera, known) do
    %House.Device{
      id: camera.id,
      name: camera.name,
      is: camera.is,
      state: if(answers?(camera, known), do: nil, else: :no_answer),
      has: [],
      keys: [],
      off?: false,
      volume: nil,
      push: :looks
    }
  end

  @doc "Whether Home Assistant has the camera now."
  @spec answers?(t(), House.State.t()) :: boolean()
  def answers?(%{entity: entity}, known), do: Heard.now(known, entity) != nil
end
