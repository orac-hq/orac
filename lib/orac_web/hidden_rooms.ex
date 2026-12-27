defmodule OracWeb.HiddenRooms do
  @moduledoc """
  The rooms that one screen does not show, eg on a tablet that stays in the kitchen. A person chooses them on the page
  Settings.

  Nobody signs in for that, so each browser keeps its own choice, in the cookie `hidden` (assets/js/kept_rooms.js). A line
  `show: no` in the file of a room hides that room on every screen, and `Orac.House` then leaves it out.

  A room keeps its remote and its devices while it is hidden. Only the page of the rooms leaves it out.
  """

  alias Orac.House.Room
  alias OracWeb.Tiles

  @typedoc "The ids of the rooms. One of them can be of a room that is gone."
  @type t :: [String.t()]

  @between "|"

  @doc "The ids that are in a cookie. What nobody can read there is none."
  @spec read(term()) :: t()
  def read(cookie) when is_binary(cookie) do
    for id <- String.split(cookie, @between, trim: true),
        id =~ ~r/\A([\w.~*+-]|%[0-9a-f]{2})+\z/i,
        id = URI.decode_www_form(id),
        String.valid?(id),
        do: id
  end

  def read(_no_cookie), do: []

  @doc "The same ids for a cookie. It can hold any letters, eg of a room with the name \"Küche\"."
  @spec write(t()) :: String.t()
  def write(hidden), do: Enum.map_join(hidden, @between, &URI.encode_www_form/1)

  @doc "Shows the room again, or hides it."
  @spec switch(t(), room_id :: String.t()) :: t()
  def switch(hidden, id), do: if(id in hidden, do: hidden -- [id], else: hidden ++ [id])

  @doc "The rooms that the page of the rooms has. The whole house is always there."
  @spec shown([Room.t()], t()) :: [Room.t()]
  def shown(rooms, hidden), do: Enum.reject(rooms, &(&1.id in hidden and not &1.house?))

  @doc "The rooms that a person can show and hide."
  @spec choice([Room.t()]) :: [Room.t()]
  def choice(rooms), do: Enum.reject(rooms, & &1.house?)

  @doc "Where the switch of a room is on the page Settings, as for a tile of `OracWeb.Tiles`."
  @spec place(room_id :: String.t()) :: Tiles.place()
  def place(id), do: {"settings", id}
end
