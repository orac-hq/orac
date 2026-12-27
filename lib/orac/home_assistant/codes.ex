defmodule Orac.HomeAssistant.Codes do
  @moduledoc """
  Which codes Orac brings to Home Assistant, and which login it does not show there again.

  A person who has signed in there comes back with a code, and Orac gets a login for it (`Orac.HomeAssistant.SignIn`). Home
  Assistant counts each code that it refuses as an attack, and it can lock out the address of Orac for that. So a begun sign-in
  brings one code. And after two codes that have brought no login, the next one has to wait until the first of them is as old as
  a sign-in can get.

  A login that Home Assistant refuses counts there in the same way. So Orac remembers it, also when it cannot delete the file.
  """

  use Agent

  # In seconds. A person can have to look for their password.
  @lasts 600

  # So many codes without a login are no attack yet, also for a Home Assistant that locks somebody out early.
  @most 2

  @spec start_link(keyword()) :: Agent.on_start()
  def start_link(_no_options),
    do: Agent.start_link(fn -> %{codes: %{}, of_no_use: nil} end, name: __MODULE__)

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
    Agent.get_and_update(__MODULE__, fn kept ->
      codes = not_too_old(kept.codes, now)

      case may_bring(codes, home_assistant, secret) do
        :ok ->
          code = %{at: now, login?: false}
          {:ok, %{kept | codes: Map.put(codes, {home_assistant, secret}, code)}}

        refused ->
          {refused, %{kept | codes: codes}}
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
    Agent.get(__MODULE__, &(&1.codes |> not_too_old(now) |> takes_another(home_assistant)))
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
    Agent.update(__MODULE__, fn %{codes: codes} = kept ->
      %{kept | codes: Map.replace_lazy(codes, {home_assistant, secret}, &%{&1 | login?: true})}
    end)
  end

  @doc "Remembers that this text, which is in the file of Orac's own login, brings no token."
  @spec of_no_use(text :: String.t()) :: :ok
  def of_no_use(text), do: Agent.update(__MODULE__, &%{&1 | of_no_use: text})

  @doc "Whether this text has brought no token before."
  @spec of_no_use?(text :: String.t()) :: boolean()
  def of_no_use?(text), do: Agent.get(__MODULE__, &(&1.of_no_use == text))
end
