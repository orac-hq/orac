defmodule OracWeb.Person do
  @moduledoc """
  Who has opened a page, and whether they are an administrator of Home Assistant. Only an administrator changes the files of
  the house, gives a new device its room, trusts a phone, and opens Orac's port.

  Inside Home Assistant, the Supervisor says who the person is. At Orac's own port, eg in Docker, a person says it with a
  sign-in at Home Assistant (`Orac.HomeAssistant.SignIn.who/2`), and their browser keeps that for 30 days. Everybody else
  there is nobody. The made-up house has no Home Assistant, and nothing real moves in it. So there everybody counts as an
  administrator.

  `administrator?` is what was so when the page opened or when the person signed in, and it says only what a page shows.
  Before each change, `now/1` asks Home Assistant again.
  """

  alias Orac.HomeAssistant
  alias Orac.HomeAssistant.Registry

  # In seconds: 30 days, and ten minutes.
  @stays 30 * 24 * 60 * 60
  @new 10 * 60

  @typedoc "`id` is the one in Home Assistant, or `nil` for somebody who has not signed in."
  @type t :: %{id: String.t() | nil, administrator?: boolean()}

  @nobody %{id: nil, administrator?: false}

  @doc "The person of a request that came through the Supervisor, by its headers."
  @spec from_home_assistant([{name :: String.t(), value :: String.t()}]) :: t()
  def from_home_assistant(headers) do
    case Map.new(headers) do
      %{"x-remote-user-id" => id, "x-remote-user-groups" => groups} ->
        %{id: id, administrator?: HomeAssistant.administrators() in String.split(groups, ",")}

      _nobody_said_who ->
        @nobody
    end
  end

  @doc "Anybody in the made-up house."
  @spec made_up() :: t()
  def made_up, do: %{id: nil, administrator?: true}

  @doc "The person at Orac's own port, by what their browser has kept (`keep/2`)."
  @spec at_the_port(kept :: map() | nil, now :: integer()) :: t()
  def at_the_port(kept, now \\ System.os_time(:second))

  def at_the_port(%{"id" => id, "until" => until}, now) when now < until,
    do: %{id: id, administrator?: true}

  def at_the_port(_nothing_or_too_old, _now), do: @nobody

  @doc "What a browser keeps once an administrator has signed in there."
  @spec keep(t(), now :: integer()) :: map()
  def keep(%{id: id, administrator?: true}, now \\ System.os_time(:second)),
    do: %{"id" => id, "until" => now + @stays}

  @doc """
  For how many seconds the sign-in that a browser has kept still counts as a new one. An old one can be on a tablet that
  everybody at home uses. So who wants to trust a phone there signs in for it (`OracWeb.PhonesLive`).
  """
  @spec new_for(kept :: map() | nil, now :: integer()) :: non_neg_integer()
  def new_for(kept, now \\ System.os_time(:second))
  def new_for(nil, _now), do: 0

  # A computer without a clock of its own can start with an old time. Then a sign-in of last week is one of tomorrow, and that is
  # no new one.
  def new_for(%{"until" => until}, now) do
    left = until - @stays + @new - now
    if left in 0..@new, do: left, else: 0
  end

  @doc "What a person reads who was an administrator when the page opened, and is none any more."
  @spec no_administrator() :: String.t()
  def no_administrator, do: "You are no longer an administrator of Home Assistant."

  @doc "Whether this person is an administrator now. If not, the sentence says why."
  @spec administrator_now(t(), Registry.ask()) :: :ok | {:error, String.t()}
  def administrator_now(person, ask \\ &HomeAssistant.ask/2) do
    case now(person, ask) do
      {:ok, %{administrator?: true}} -> :ok
      {:ok, _somebody_else} -> {:error, no_administrator()}
      {:error, sentence} -> {:error, sentence}
    end
  end

  @doc """
  The same person with the right that they have now, or a sentence that says why nobody knows it. `ask` is what asks Home
  Assistant.
  """
  @spec now(t(), Registry.ask()) :: {:ok, t()} | {:error, String.t()}
  def now(person, ask \\ &HomeAssistant.ask/2)
  def now(%{id: nil} = person, _ask), do: {:ok, person}

  def now(%{id: id} = person, ask) do
    case HomeAssistant.administrator(id, ask) do
      {:ok, administrator?} -> {:ok, %{person | administrator?: administrator?}}
      {:error, trouble} -> {:error, HomeAssistant.why(trouble)}
    end
  end
end
