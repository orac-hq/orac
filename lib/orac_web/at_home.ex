defmodule OracWeb.AtHome do
  @moduledoc """
  Lets in only what comes from the home network.

  Orac has no sign-in, because only the people at home can reach it. But a web site from outside runs in the browser of
  somebody at home, so it can reach Orac too. It can point its own name at Orac's address, and then its page reads
  Orac's pages and pushes the keys. Or it can send something straight to that address. The browser always says under
  which name it asks, and which site sends the rest. So Orac answers only where both are an address or a name that no
  web site outside can have.

  This plug asks for each page and file. A live link does not go through it, so `check_origin` in config/config.exs asks
  for that. `PHX_HOST` in config/runtime.exs adds a name of your own.
  """
  @behaviour Plug

  import Plug.Conn

  alias OracWeb.Endpoint

  # The first three are for home networks alone. Tailscale gives out the last one, and nobody else can say where such a
  # name points.
  @endings ~w(.local .internal .home.arpa .ts.net)

  @impl Plug
  def init(options), do: options

  @impl Plug
  def call(conn, _options) do
    sites = conn |> get_req_header("origin") |> Enum.map(&URI.parse/1)

    if name?(conn.host, Endpoint.host()) and Enum.all?(sites, &origin?/1),
      do: conn,
      else: refuse(conn)
  end

  @doc "Is this site one at home? A browser that hides the site says `null`, and that is none."
  @spec origin?(URI.t()) :: boolean()
  def origin?(%URI{scheme: scheme, host: host})
      when scheme in ["http", "https"] and is_binary(host),
      do: name?(host, Endpoint.host())

  def origin?(%URI{}), do: false

  defp refuse(conn) do
    conn
    |> put_resp_content_type("text/plain")
    |> send_resp(403, "Orac does not answer under this name. Open it by its address.\n")
    |> halt()
  end

  @doc "Can only a home network have this name or address? `own` is the name that a person gave to Orac in the settings."
  @spec name?(String.t(), String.t()) :: boolean()
  def name?(own, own), do: true

  def name?(host, _own) do
    case address(host) do
      {:ok, address} -> private?(address)
      {:error, :einval} -> not String.contains?(host, ".") or String.ends_with?(host, @endings)
    end
  end

  # An address of IPv6 comes in brackets here, and without them from `URI`.
  defp address(host) do
    host
    |> String.trim_leading("[")
    |> String.trim_trailing("]")
    |> to_charlist()
    |> :inet.parse_strict_address()
  end

  # The addresses that belong to one network alone. Those from 100.64 to 100.127 are the ones of Tailscale.
  defp private?({10, _, _, _}), do: true
  defp private?({100, second, _, _}), do: second in 64..127
  defp private?({127, _, _, _}), do: true
  defp private?({169, 254, _, _}), do: true
  defp private?({172, second, _, _}), do: second in 16..31
  defp private?({192, 168, _, _}), do: true
  defp private?({0, 0, 0, 0, 0, 0, 0, 1}), do: true

  defp private?({first, _, _, _, _, _, _, _}),
    do: first in 0xFC00..0xFDFF or first in 0xFE80..0xFEBF

  defp private?(_address), do: false
end
