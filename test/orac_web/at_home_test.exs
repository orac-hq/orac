defmodule OracWeb.AtHomeTest do
  use OracWeb.ConnCase, async: true

  alias OracWeb.{AtHome, TestHouse}

  # Phoenix writes many lines for each live link that it refuses.
  @moduletag :capture_log

  @at_home ~w(
    localhost orac my-computer.local orac.internal orac.home.arpa my-computer.tail1234.ts.net
    10.0.0.5 100.100.1.2 127.0.0.1 169.254.7.7 172.16.0.9 172.31.0.9 [::1] [fd00::5] [fe80::1]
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

    test "success: a live link opens from a page of #{host}", %{conn: conn} do
      conn = put_req_header(conn, "origin", "http://#{unquote(host)}:4640")
      assert %{"token" => _token} = conn |> get("/live/longpoll?vsn=2.0.0") |> json_response(200)
    end
  end

  for host <- @foreign do
    test "failure: Orac does not answer under #{host}", %{conn: conn} do
      assert %{conn | host: unquote(host)} |> get(~p"/rooms") |> text_response(403) =~
               "under this name"
    end

    test "failure: no live link opens from a page of #{host}", %{conn: conn} do
      conn = put_req_header(conn, "origin", "http://#{unquote(host)}:4640")

      assert conn |> get("/live/websocket?vsn=2.0.0") |> response(403)
      # This one says it in its answer.
      assert conn |> get("/live/longpoll?vsn=2.0.0") |> json_response(200) == %{"status" => 403}
    end
  end

  # Most homes have their addresses here. No such address stands in this repo, because it could be the one of a real home.
  test "success: Orac answers to each address that begins with 192 and 168" do
    for third <- [0, 1, 255],
        do: assert(AtHome.name?(Enum.join([192, 168, third, 20], "."), "localhost"))
  end

  test "success: Orac answers to the name of its own from the settings, and to no other one of that domain" do
    assert AtHome.name?("orac.web-site.example", "orac.web-site.example")
    refute AtHome.name?("www.web-site.example", "orac.web-site.example")
    refute AtHome.name?("my-orac.web-site.example", "orac.web-site.example")
  end

  test "failure: a foreign name gets no file either", %{conn: conn} do
    assert conn |> get("/favicon.ico") |> response(200)
    assert %{conn | host: "web-site.example"} |> get("/favicon.ico") |> response(403)
  end

  # A form of a web site can go to any address. It needs no foreign name for Orac.
  test "failure: a web site cannot send Orac anything", %{conn: conn} do
    conn = put_req_header(conn, "origin", "https://web-site.example")
    assert conn |> post("/", %{"key" => "off"}) |> response(403)
  end

  # A browser says `null` for a page that it keeps apart, eg in a frame or from a file.
  for origin <- ["null", "file://", "app://localhost", "nonsense"] do
    test "failure: no live link opens from the origin #{origin}", %{conn: conn} do
      conn = put_req_header(conn, "origin", unquote(origin))
      assert conn |> get("/live/websocket?vsn=2.0.0") |> response(403)
    end
  end
end
