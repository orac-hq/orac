defmodule Orac.Phones do
  @moduledoc """
  The phones that this house trusts.

  Most things in a house take a push from everybody at home. Some need more, eg the picture of a camera. For these, Orac takes an order
  only from a phone that an administrator has trusted, and only with a signature. Before the phone signs, it looks at the face of the
  person, or it asks for their finger or its code.

  How a phone gets there:

  1. An administrator asks for a code (`code/3`). Their page shows it to the new phone. It works once, for ten minutes.
  2. The app on the phone makes a key with two halves. One never leaves the phone. The other one comes here, with a proof that the phone
     knows the code, and with a signature (`trust/3`). The proof is about this one key, so nobody can put another key in its place on the
     way.

  How an order goes:

  1. Orac gives the phone a number for the order (`number/5`). It works once, for 30 seconds.
  2. The phone signs the number, the order and the name of the thing (`accept/3`). Orac has kept all three, so a signature for something
     else does not fit.

  The list of the phones is in a file (`Orac.Phones.Server`). It has no secret, because the half of a key that signs is only in the phone.
  """

  alias Orac.Editor
  alias Orac.OneLine
  alias Orac.Phones.{Server, Signed}

  @typedoc "A phone on the list. An administrator has given it the name. `came` says since when Orac trusts it."
  @type phone :: %{id: String.t(), name: String.t(), came: DateTime.t()}

  @typedoc """
  What a phone sends, with these texts as keys.

  - for `trust/3`: `key`, `proof`, `signature`, and `was`, the id that this phone had before, if it had one.
  - for `accept/3`: `number`, `signature`, and `with`, a text that the order brings, if it brings one.
  """
  @type request :: %{optional(String.t()) => term()}

  # In letters.
  @longest_name 50

  @doc "How many letters the name of a phone can have."
  @spec longest_name() :: pos_integer()
  def longest_name, do: @longest_name

  @doc """
  A code for a new phone with this name, eg "Anna's iPhone".

  `phone` is the id that the phone will have, so a page can see when it has come. `until` is the time when the code ends, in seconds, as
  `System.os_time/1` counts them. A name has a letter at least, and at most as many as `longest_name/0` says.
  """
  @spec code(Editor.person(), name :: String.t(), GenServer.server()) ::
          {:ok, %{phone: String.t(), code: String.t(), until: integer()}}
          | {:error, :not_allowed | :name}
  def code(person, name, server \\ Server)

  def code(%{administrator?: true}, name, server) do
    name = String.trim(name)

    if String.length(name) in 1..@longest_name and OneLine.one?(name),
      do: {:ok, Server.code(server, name)},
      else: {:error, :name}
  end

  def code(_nobody, _name, _server), do: {:error, :not_allowed}

  @doc """
  Puts the phone that has sent this on the list, and gives its id. `house` is the id of this house.

  With `:code`, it does not know a code that is open, or something in the request does not fit. With `:used`, another phone has used that
  code. The phone that has used it gets its id once more, because the first answer can get lost. With `:not_kept`, the disk takes nothing
  now, so nothing has changed.

  A phone that was on the list before says so with `was`. It takes the place of that entry when an administrator has given both the same
  name. Else both stay on the list.
  """
  @spec trust(house :: String.t(), request(), GenServer.server()) ::
          {:ok, id :: String.t()} | {:error, :code | :used | :not_kept}
  def trust(house, request, server \\ Server) do
    was = request["was"]

    with {:ok, key} <- Signed.key(request["key"]),
         {:ok, words} <- Signed.trust(house, request["key"], was),
         true <- Signed.fits?(words, request["signature"], key) do
      Server.trust(server, %{words: words, proof: request["proof"], key: key, was: was})
    else
      _it_does_not_fit -> {:error, :code}
    end
  end

  @doc "The phones on the list. The one that came first is the first one."
  @spec all(GenServer.server()) :: [phone()]
  def all(server \\ Server), do: Server.all(server)

  @doc """
  Takes this phone off the list. Then its next order does nothing, also one that has its number already. With the id of a phone that has
  not come yet, its code ends.

  With `:not_kept`, the disk takes nothing now, so the phone is still on the list.
  """
  @spec remove(Editor.person(), id :: String.t(), GenServer.server()) ::
          :ok | {:error, :not_allowed | :not_kept}
  def remove(person, id, server \\ Server)
  def remove(%{administrator?: true}, id, server), do: Server.remove(server, id)
  def remove(_nobody, _id, _server), do: {:error, :not_allowed}

  @doc """
  A number for one order of this phone, eg "look home/hall/camera". `name` is the name of the thing, as the phone shows it to the person.
  Nothing has happened then.
  """
  @spec number(
          house :: String.t(),
          phone :: String.t() | nil,
          order :: String.t(),
          name :: String.t(),
          GenServer.server()
        ) :: {:ok, String.t()} | {:error, :phone}
  def number(house, phone, order, name, server \\ Server),
    do: Server.number(server, %{house: house, phone: phone, order: order, name: name})

  @doc """
  Takes a signed order. It gives the order that belongs to the number, and the id of the phone that has signed it. Nobody can use that
  number again, and the older numbers of that phone end too.

  With `:number`, there is no such number any more. With `:signature`, the signature is not the one of that phone for that order.
  """
  @spec accept(house :: String.t(), request(), GenServer.server()) ::
          {:ok, order :: String.t(), phone :: String.t()} | {:error, :number | :signature}
  def accept(house, request, server \\ Server) do
    # Not in the one process for all phones, because this text can be long.
    case Signed.more(request["with"]) do
      {:ok, more} ->
        number = request["number"]
        signature = request["signature"]
        Server.accept(server, %{house: house, number: number, more: more, signature: signature})

      :error ->
        {:error, :signature}
    end
  end

  @doc "From now on, the caller gets `:phones_changed` when a phone has come or gone."
  @spec subscribe(GenServer.server()) :: :ok | {:error, term()}
  def subscribe(server \\ Server),
    do: Phoenix.PubSub.subscribe(Orac.PubSub, Server.topic(server))
end
