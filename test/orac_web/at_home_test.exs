defmodule OracWeb.AtHomeTest do
  use OracWeb.ConnCase, async: true

  alias OracWeb.{AtHome, TestHouse}

  @at_home ~w(
    localhost orac my-computer.local orac.internal orac.home.arpa my-computer.tail1234.ts.net
    10.0.0.5 100.100.1.2 127.0.0.1 169.254.7.7 172.16.0.9 172.31.0.9 192.168.77.5 [::1] [fd00::5] [fe80::1]
  )

  # The last ones look like a name at home, or stand right beside the addresses of one.
  @foreign ~w(
    web-site.example www.web-site.example 203.0.113.7 [2001:db8::7]
    my-computer.local.web-site.example web-site-local.example weblocal.example. notlocal.xlocal
    100.63.0.1 100.128.0.1 172.15.0.1 172.32.0.1 192.169.1.20 [fec0::1]
  )

  for host <- @at_home do
    test "success: Orac opens under #{host}", %{conn: conn, test: test} do
      conn = init_test_session(conn, %{"house" => TestHouse.start(test)})

      assert %{conn | host: unquote(host)} |> get(~p"/rooms") |> html_response(200) =~
               "Cellar"
    end

    # Something in front of Orac can give it https, and another port.
    for site <- ["http://#{host}:4640", "https://#{host}"] do
      test "success: a live link opens under #{host} from #{site}", %{conn: conn} do
        conn = put_req_header(%{conn | host: unquote(host)}, "origin", unquote(site))
        assert ask_for_link(conn).state == :upgraded
      end
    end
  end

  for host <- @foreign do
    test "failure: Orac does not answer under #{host}, and opens no live link", %{conn: conn} do
      conn = %{conn | host: unquote(host)}

      for answer <- [get(conn, "/rooms"), ask_for_link(conn)] do
        assert text_response(answer, 403) =~ "under this name"
      end
    end
  end

  # A web site can send something to any address, so it needs no name for that. With Tailscale, a page under .ts.net can
  # be one for the whole internet. A browser says `null` for a page that it keeps apart, eg in a frame or from a file.
  for site <- [
        "https://web-site.example",
        "https://a-stranger.tail1234.ts.net",
        "http://my-printer.local",
        "http://localhost.web-site.example",
        "null",
        "file://",
        "app://localhost",
        "nonsense"
      ] do
    test "failure: #{site} can send nothing to Orac, and opens no live link", %{conn: conn} do
      conn = put_req_header(conn, "origin", unquote(site))

      assert conn |> post("/", %{"key" => "off"}) |> response(403)
      assert conn |> ask_for_link() |> response(403)
    end
  end

  test "success: Orac answers to the name of its own from the settings, and to no other one of that domain" do
    assert AtHome.name?("orac.web-site.example", "orac.web-site.example")
    refute AtHome.name?("www.web-site.example", "orac.web-site.example")
    refute AtHome.name?("my-orac.web-site.example", "orac.web-site.example")
  end

  # Something in front of Orac can ask it by its address. The name from the settings is `localhost` here.
  test "success: a page under the name from the settings reaches Orac by its address too", %{
    conn: conn
  } do
    conn = put_req_header(%{conn | host: "10.0.0.5"}, "origin", "https://localhost")
    assert ask_for_link(conn).state == :upgraded
  end

  # Phoenix has another way too, with requests that wait for an answer. No page of Orac takes it.
  test "failure: a live page has one way to Orac, and there is no second one", %{conn: conn} do
    assert conn |> get("/live/longpoll?vsn=2.0.0") |> response(404)
    assert conn |> post("/live/longpoll?vsn=2.0.0") |> response(404)
  end

  test "failure: a foreign name gets no file either", %{conn: conn} do
    assert conn |> get("/favicon.ico") |> response(200)
    assert %{conn | host: "web-site.example"} |> get("/favicon.ico") |> response(403)
  end
end
