defmodule Orac.HomeAssistant.Codes do
  @moduledoc """
  Which codes Orac brings to Home Assistant.

  A person who has signed in there comes back with a code, and Orac gets a login for it (`Orac.HomeAssistant.SignIn`). Home
  Assistant counts each code that it refuses as an attack, and it can lock out the address of Orac for that. So a begun sign-in
  brings one code. And after two codes that have brought no login, the next one has to wait until the first of them is as old as
  a sign-in can get.
  """

  use Agent

  # In seconds. A person can have to look for their password.
  @lasts 600

  # So many codes without a login are no attack yet, also for a Home Assistant that locks somebody out early.
  @most 2

  @spec start_link(keyword()) :: Agent.on_start()
  def start_link(_no_options), do: Agent.start_link(fn -> %{} end, name: __MODULE__)

  @doc "For so many seconds after its beginning, a sign-in can bring its code."
  @spec lasts() :: pos_integer()
  def lasts, do: @lasts

  @doc """
  Says before Orac brings a code whether it may do that. `home_assistant` is the address to which the code goes, and `secret` is
  the one of the begun sign-in. `now` is in seconds.
  """
  @spec bring(home_assistant :: String.t(), secret :: String.t(), now :: integer()) ::
          :ok | {:error, :brought_already | :too_many_codes}
  def bring(home_assistant, secret, now \\ System.monotonic_time(:second)) do
    Agent.get_and_update(__MODULE__, fn codes ->
      codes = not_too_old(codes, now)

      case may_bring(codes, home_assistant, secret) do
        :ok -> {:ok, Map.put(codes, {home_assistant, secret}, %{at: now, login?: false})}
        refused -> {refused, codes}
      end
    end)
  end

  defp may_bring(codes, home_assistant, secret) do
    if is_map_key(codes, {home_assistant, secret}),
      do: {:error, :brought_already},
      else: takes_another(codes, home_assistant)
  end

  @doc "Says whether a new sign-in could bring its code now. A person wants to know that before they type a password."
  @spec takes_another(home_assistant :: String.t()) :: :ok | {:error, :too_many_codes}
  def takes_another(home_assistant) do
    now = System.monotonic_time(:second)
    Agent.get(__MODULE__, &(&1 |> not_too_old(now) |> takes_another(home_assistant)))
  end

  defp takes_another(codes, home_assistant) do
    no_login = for {{^home_assistant, _secret}, %{login?: false}} <- codes, do: 1
    if length(no_login) < @most, do: :ok, else: {:error, :too_many_codes}
  end

  defp not_too_old(codes, now),
    do: Map.reject(codes, fn {_sign_in, code} -> now - code.at >= @lasts end)

  @doc "The code of this sign-in has brought a login. So it counts no more, but the sign-in still brings no other one."
  @spec has_a_login(home_assistant :: String.t(), secret :: String.t()) :: :ok
  def has_a_login(home_assistant, secret) do
    Agent.update(__MODULE__, fn codes ->
      Map.replace_lazy(codes, {home_assistant, secret}, &%{&1 | login?: true})
    end)
  end
end
