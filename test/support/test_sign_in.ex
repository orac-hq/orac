defmodule OracWeb.TestSignIn do
  @moduledoc """
  A person who signs in at Home Assistant in the browser of a test, eg for the files of the house. Its page of the sign-in is
  the one of `Orac.LoginServer`, and the person is Anna.
  """

  import ExUnit.Assertions, only: [assert_receive: 1]
  import ExUnit.Callbacks, only: [start_supervised!: 1]
  import Phoenix.ConnTest
  import Plug.Conn

  alias Orac.HomeAssistant.{Link, SignIn}
  alias Orac.{HomeAssistantServer, LoginServer}

  @endpoint OracWeb.Endpoint
  @orac "http://orac.local:4650"

  @doc "Orac has its own login already. `people` are those of the house, when that login is the one of an administrator."
  def orac_signs_in(lists) do
    begun = SignIn.begin(@orac)
    {:ok, %{id: "anna"}} = SignIn.finish(begun, begun |> SignIn.page("a state") |> code())
    start_link_to(HomeAssistantServer.start([], :port, lists))
  end

  defp code(page) do
    %URI{query: query} = page |> LoginServer.sign_in() |> URI.parse()
    query |> URI.decode_query() |> Map.fetch!("code")
  end

  @doc "Starts the link of Orac to this Home Assistant. Then Orac can ask it which right a person has."
  def start_link_to(url) do
    start_supervised!({Link, owner: self(), url: url, plans: fn -> [] end})
    assert_receive {:home_assistant, :up}
  end

  @doc "What the browser does with this form. It says under which address it has opened Orac."
  def begin(conn, form) do
    %{conn | host: "orac.local"}
    |> put_req_header("origin", @orac)
    |> post(form)
  end

  @doc "Anna signs in at Home Assistant and comes back in the same browser."
  def sign_in(conn, form) do
    begun = begin(conn, form)
    back = begun |> redirected_to() |> LoginServer.sign_in() |> URI.parse()
    begun |> recycle() |> get("#{back.path}?#{back.query}")
  end
end
