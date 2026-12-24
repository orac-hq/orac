defmodule OracWeb.Person do
  @moduledoc """
  Who has opened a page, and whether they may change the files of the house.

  Only an administrator of Home Assistant may do that. Inside Home Assistant, the Supervisor says who the person is. At
  Orac's own port nobody has signed in, so nobody may do it there. The made-up house has no Home Assistant, and nothing real
  moves in it. So there everybody may.

  `administrator?` is what was so when the page opened, and it says only what a page shows. Before each change, `now/1` asks
  Home Assistant again.
  """

  alias Orac.HomeAssistant
  alias Orac.HomeAssistant.Registry

  @typedoc "`id` is the one in Home Assistant, or `nil` for somebody who has not signed in."
  @type t :: %{id: String.t() | nil, administrator?: boolean()}

  @doc "The person of a request that came through the Supervisor, by its headers."
  @spec from_home_assistant([{name :: String.t(), value :: String.t()}]) :: t()
  def from_home_assistant(headers) do
    case Map.new(headers) do
      %{"x-remote-user-id" => id, "x-remote-user-groups" => groups} ->
        %{id: id, administrator?: "system-admin" in String.split(groups, ",")}

      _nobody_said_who ->
        at_the_port(false)
    end
  end

  @doc "Anybody at Orac's own port."
  @spec at_the_port(made_up_house? :: boolean()) :: t()
  def at_the_port(made_up_house?), do: %{id: nil, administrator?: made_up_house?}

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
