defmodule Orac.HomeAssistant.SignIn do
  @moduledoc """
  The sign-in at a Home Assistant that does not run Orac as one of its apps, eg in Docker.

  A person signs in on Home Assistant's own page, so Orac never sees a name or a password. Home Assistant then gives Orac
  a login of its own. Orac keeps that in a file that only its user can read, and gets a token with it at the moment of
  use.

  The person sees that login in Home Assistant, in their profile under "Security", and can take it away there. Orac then
  forgets it, and somebody has to sign in again.

  A person can also sign in only to say who they are, because not everybody may change the files of the house. Orac keeps
  no login of them (`who/2`).

  `config :orac, :sign_in` is the address of Home Assistant. Where Orac needs no sign-in, it is not set.
  """

  require Logger

  alias Orac.HomeAssistant.{Codes, OneQuestion, Wire}
  alias Orac.{JsonRequest, PrivateFile}

  @topic "sign_in"

  # Home Assistant on the computer of Orac. A phone finds it under the name that it has for Orac.
  @this_computer ~w(localhost 127.0.0.1 ::1)

  @typedoc "A sign-in on its way: the address of Orac in the browser of that person, and a secret."
  @type begun :: {orac :: String.t(), secret :: String.t()}

  @typedoc """
  Who has signed in. `administrator?` is what Home Assistant says in that moment, and it is only for what a page shows then.
  Before each change, Orac asks again (`Orac.HomeAssistant.administrator/2`).
  """
  @type person :: %{id: String.t(), administrator?: boolean()}

  @typedoc "Nobody answered at the address of Home Assistant."
  @type no_answer :: {:no_answer, home_assistant :: String.t(), reason :: term()}

  @doc "Is there a Home Assistant with a page where a person can sign in for Orac?"
  @spec possible?() :: boolean()
  def possible?, do: home_assistant() != nil

  @doc "Must somebody sign in, before Orac can reach Home Assistant?"
  @spec needed?() :: boolean()
  def needed?, do: possible?() and kept() == {:error, :no_token}

  @doc "From now on, this process hears `{:sign_in, needed?}` when that changes."
  @spec subscribe() :: :ok
  def subscribe, do: Phoenix.PubSub.subscribe(Orac.PubSub, @topic)

  @doc """
  Can a sign-in work now? A person wants to know that before they type a password.

  Their browser can know a name of Home Assistant that Orac does not, eg `homeassistant.local` while Orac runs in Docker. And
  after some sign-ins that did not work, the next one has to wait (`Orac.HomeAssistant.Codes`).
  """
  @spec can_work() :: :ok | {:error, no_answer() | :too_many_codes}
  def can_work do
    with :ok <- Codes.takes_another(home_assistant()),
         {:ok, _any_answer} <- request(&JsonRequest.get(&1 <> "/auth/authorize")),
         do: :ok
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

  @doc """
  Gets the login for Orac, with the `code` that the person brought from Home Assistant's page. It gives that person too, or
  `nil` when Home Assistant does not say who they are. Orac has its login all the same.
  """
  @spec finish(begun(), String.t()) :: {:ok, person() | nil} | {:error, term()}
  def finish(begun, code) do
    with {:ok, login} <- login(begun, code), :ok <- keep(login) do
      Logger.info("Somebody has signed in for Orac at Home Assistant")
      tell()

      with {:error, reason} <- whose(login) do
        Logger.warning("Nobody knows who has signed in for Orac: #{inspect(reason)}")
        {:ok, nil}
      end
    end
  end

  # A login that Orac cannot keep is of no use, so Home Assistant gets it back. After some troubles of a disk, it is in the file
  # all the same.
  defp keep(login) do
    sentence = "Orac cannot keep its login for Home Assistant."

    with :error <- PrivateFile.write(file(), Jason.encode!(login), sentence) do
      remove()
      give_back(login)
      {:error, :not_kept}
    end
  end

  @doc """
  The id of the person who brought this `code` from Home Assistant's page. Orac asks that once, and then gives the login back.
  """
  @spec who(begun(), String.t()) :: {:ok, person_id :: String.t()} | {:error, term()}
  def who(begun, code) do
    with {:ok, login} <- login(begun, code) do
      whose = whose(login)
      give_back(login)
      with {:ok, %{id: id}} <- whose, do: {:ok, id}
    end
  end

  defp login({orac, secret}, code) do
    fields = %{client_id: client(orac), code: code, code_verifier: secret}

    with :ok <- Codes.bring(home_assistant(), secret),
         {:ok, login} <- ask("authorization_code", fields, "refresh_token") do
      Codes.has_a_login(home_assistant(), secret)
      {:ok, %{client_id: client(orac), refresh_token: login}}
    else
      {:error, {:refused, _why}} = refused ->
        show_the_own_login()
        refused

      {:error, reason} ->
        {:error, reason}
    end
  end

  # Home Assistant counts what it has refused from the address of Orac, until Orac comes from there with a login that is right.
  defp show_the_own_login, do: with({:ok, token} <- token(), do: ask_who(token))

  defp whose(login) do
    with {:ok, token} <- ask("refresh_token", login, "access_token"),
         {:ok, %{"id" => id} = says} <- ask_who(token),
         do: {:ok, %{id: id, administrator?: says["is_admin"] == true}}
  end

  defp ask_who(token),
    do: OneQuestion.ask(Wire.address(home_assistant()), token, "auth/current_user")

  # Home Assistant itself takes a login away that nobody has used for 90 days.
  defp give_back(%{refresh_token: login}) do
    case request(&JsonRequest.post(&1 <> "/auth/revoke", {:form, %{token: login}})) do
      {:ok, {200, _no_words}} ->
        :ok

      trouble ->
        Logger.warning(
          "Home Assistant did not take back a login that Orac does not need: #{inspect(trouble)}"
        )
    end
  end

  @doc "A new token for Home Assistant's API. It lasts for half an hour, so ask for one at the moment of use."
  @spec token() :: {:ok, String.t()} | {:error, term()}
  def token, do: with({:ok, text} <- kept(), do: token(text))

  defp token(text) do
    with {:ok, login} <- read(text),
         {:ok, token} <- ask("refresh_token", login, "access_token") do
      {:ok, token}
    else
      {:error, :no_login} ->
        aside = PrivateFile.put_aside(file())
        nobody_signed_in(text, "Orac cannot read its login for Home Assistant. #{aside}")

      # Home Assistant counts each refusal as an attack. So Orac asks no second time with a login that has gone.
      {:error, {:refused, why}} ->
        remove()
        nobody_signed_in(text, "Home Assistant does not take Orac's login any more (#{why})")

      {:error, reason} ->
        {:error, reason}
    end
  end

  # What the file says. A text that has brought no token counts as none. Its file can still be there, eg on a disk that only reads.
  defp kept do
    with {:ok, text} <- File.read(file()), false <- Codes.of_no_use?(text) do
      {:ok, text}
    else
      true -> {:error, :no_token}
      {:error, :enoent} -> {:error, :no_token}
      {:error, reason} -> {:error, reason}
    end
  end

  defp read(text) do
    case Jason.decode(text) do
      {:ok, %{"client_id" => _orac, "refresh_token" => _login} = login} -> {:ok, login}
      _orac_did_not_write_it -> {:error, :no_login}
    end
  end

  # Two processes can hear of a refusal at the same moment, and then the second one finds no file.
  defp remove do
    with {:error, reason} when reason != :enoent <- File.rm(file()),
         do: Logger.error("Orac cannot delete that login: #{:file.format_error(reason)}")
  end

  defp nobody_signed_in(text, trouble) do
    Codes.of_no_use(text)
    Logger.warning("#{trouble}. Somebody has to sign in again")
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
