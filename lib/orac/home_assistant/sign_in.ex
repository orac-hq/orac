defmodule Orac.HomeAssistant.SignIn do
  @moduledoc """
  The sign-in at a Home Assistant that does not run Orac as one of its apps, eg in Docker.

  A person signs in on Home Assistant's own page, so Orac never sees a name or a password. Home Assistant then gives Orac
  a login of its own. Orac keeps that in a file that only its user can read, and gets a token with it at the moment of
  use.

  The person sees that login in Home Assistant, in their profile under "Security", and can take it away there. Orac then
  forgets it, and somebody has to sign in again.

  `config :orac, :sign_in` is the address of Home Assistant. Where Orac needs no sign-in, it is not set.
  """

  require Logger

  alias Orac.{JsonRequest, PrivateFile}

  @topic "sign_in"

  # Home Assistant on the computer of Orac. A phone finds it under the name that it has for Orac.
  @this_computer ~w(localhost 127.0.0.1 ::1)

  @typedoc "A sign-in on its way: the address of Orac in the browser of that person, and a secret."
  @type begun :: {orac :: String.t(), secret :: String.t()}

  @typedoc "Nobody answered at the address of Home Assistant."
  @type no_answer :: {:no_answer, home_assistant :: String.t(), reason :: term()}

  @doc "Must somebody sign in, before Orac can reach Home Assistant?"
  @spec needed?() :: boolean()
  def needed?, do: home_assistant() != nil and not File.exists?(file())

  @doc "From now on, this process hears `{:sign_in, needed?}` when that changes."
  @spec subscribe() :: :ok
  def subscribe, do: Phoenix.PubSub.subscribe(Orac.PubSub, @topic)

  @doc """
  Can Orac reach Home Assistant? The browser of a person can know a name that Orac does not, eg `homeassistant.local`
  while Orac runs in Docker. Then no sign-in can work.
  """
  @spec reach() :: :ok | {:error, no_answer()}
  def reach do
    with {:ok, _any_answer} <- request(&JsonRequest.get(&1 <> "/auth/authorize")), do: :ok
  end

  @doc """
  Begins a sign-in. `orac` is the address under which the browser of that person opened Orac, eg
  `http://orac.local:4650`.
  """
  @spec begin(String.t()) :: begun()
  def begin(orac),
    do: {orac, 32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)}

  @doc """
  The page of Home Assistant where the person signs in. It shows them the address of Orac.

  Home Assistant then sends the person to `/signed-in` at that address, with a `code` and with this `state`.
  """
  @spec page(begun(), String.t()) :: String.t()
  def page({orac, secret}, state) do
    asks = [
      response_type: "code",
      client_id: client(orac),
      redirect_uri: orac <> "/signed-in",
      state: state,
      code_challenge: :sha256 |> :crypto.hash(secret) |> Base.url_encode64(padding: false),
      code_challenge_method: "S256"
    ]

    home_assistant()
    |> URI.parse()
    |> for_browser(URI.parse(orac))
    |> URI.append_path("/auth/authorize")
    |> URI.append_query(URI.encode_query(asks))
    |> URI.to_string()
  end

  defp for_browser(%URI{host: host} = home_assistant, orac) when host in @this_computer,
    do: %{home_assistant | host: orac.host}

  defp for_browser(home_assistant, _orac), do: home_assistant

  # Under this name, Home Assistant knows Orac.
  defp client(orac), do: orac <> "/"

  @doc "Gets the login for Orac, with the `code` that the person brought from Home Assistant's page."
  @spec finish(begun(), String.t()) :: :ok | {:error, term()}
  def finish({orac, secret}, code) do
    fields = %{client_id: client(orac), code: code, code_verifier: secret}

    with {:ok, login} <- ask("authorization_code", fields, "refresh_token") do
      PrivateFile.write!(file(), Jason.encode!(%{client_id: client(orac), refresh_token: login}))
      Logger.info("Somebody has signed in for Orac at Home Assistant")
      tell()
    end
  end

  @doc "A new token for Home Assistant's API. It lasts for half an hour, so ask for one at the moment of use."
  @spec token() :: {:ok, String.t()} | {:error, term()}
  def token do
    with {:ok, login} <- File.read(file()),
         {:ok, token} <- ask("refresh_token", Jason.decode!(login), "access_token") do
      {:ok, token}
    else
      {:error, :enoent} -> {:error, :no_token}
      {:error, {:refused, why}} -> forget(why)
      {:error, reason} -> {:error, reason}
    end
  end

  # Home Assistant counts each refusal as an attack. So Orac asks no second time with a login that has gone.
  defp forget(why) do
    Logger.warning(
      "Home Assistant does not take Orac's login any more (#{why}). Somebody has to sign in again"
    )

    File.rm!(file())
    tell()
    {:error, :no_token}
  end

  defp ask(with_what, fields, for_what) do
    form = {:form, Map.put(fields, "grant_type", with_what)}

    case request(&JsonRequest.post(&1 <> "/auth/token", form)) do
      {:ok, {200, %{^for_what => secret}}} ->
        {:ok, secret}

      {:ok, {status, %{"error" => why}}} when status in [400, 403] ->
        {:error, {:refused, why}}

      {:ok, {status, _no_word_of_it}} ->
        {:error, "#{home_assistant()} answered with #{status}, and gave no #{for_what}"}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp request(send_to) do
    address = home_assistant()
    with {:error, reason} <- send_to.(address), do: {:error, {:no_answer, address, reason}}
  end

  defp tell, do: Phoenix.PubSub.broadcast(Orac.PubSub, @topic, {:sign_in, needed?()})

  defp home_assistant, do: Application.get_env(:orac, :sign_in)
  defp file, do: :orac |> Application.fetch_env!(:data) |> Path.join("home_assistant")
end
