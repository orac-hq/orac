defmodule Orac.JsonRequest do
  @moduledoc """
  One request over HTTP, with JSON in the answer.

  It goes to that one address and to no other, because a request can carry a secret.

  A server on this computer can listen on a file in place of a port (Orac.SocketFile).
  """

  alias Orac.SocketFile

  @options [connect_timeout: 3_000, timeout: 10_000, autoretry: 0, autoredirect: false]

  @typedoc "The body of a request, as the fields of a form, as JSON, or as bytes that only the server understands, eg a sound."
  @type body :: {:form, map()} | {:json, map()} | {:bytes, binary()}

  @typedoc "The status and the JSON of an answer. It is `nil` when the answer is something else."
  @type answer :: {:ok, {status :: pos_integer(), json :: term()}} | {:error, term()}

  @spec get(String.t(), [{String.t(), String.t()}]) :: answer()
  def get(url, headers \\ []), do: send_out(:get, url, headers, [], [])

  @doc """
  The option `:timeout` is how long the answer can take, in milliseconds.

  Erlang's client writes the names of all headers in small letters. With bytes as the body, they go out as they stand here.
  """
  @spec post(String.t(), body(), [{String.t(), String.t()}], timeout: pos_integer()) :: answer()
  def post(url, body, headers \\ [], options \\ [])

  def post(url, {:form, fields}, headers, options) do
    type = ~c"application/x-www-form-urlencoded"
    send_out(:post, url, headers, [type, URI.encode_query(fields)], options)
  end

  def post(url, {:json, json}, headers, options),
    do: send_out(:post, url, headers, [~c"application/json", Jason.encode!(json)], options)

  # The client adds no header of its own to such a request.
  def post(url, {:bytes, bytes}, headers, options) do
    type = "application/octet-stream"
    length = Integer.to_string(byte_size(bytes))
    headers = [{"Host", host(url)}, {"Content-Type", type}, {"Content-Length", length} | headers]
    send_out(:post, url, headers, [to_charlist(type), bytes], options, headers_as_is: true)
  end

  defp send_out(method, url, headers, body, options, about_the_request \\ []) do
    {url, client} = way(url)
    headers = for {name, value} <- headers, do: {to_charlist(name), to_charlist(value)}
    request = List.to_tuple([to_charlist(url), headers | body])

    options = Keyword.merge(@options, options)
    about_the_request = [body_format: :binary] ++ about_the_request

    with {:ok, {{_version, status, _words}, _headers, body}} <-
           :httpc.request(method, request, options, about_the_request, client),
         do: {:ok, {status, json(body)}}
  end

  defp host(url) do
    {url, _client} = way(url)
    %URI{host: host, port: port} = URI.parse(url)
    "//" <> host_and_port = URI.to_string(%URI{host: host, port: port})
    host_and_port
  end

  # Erlang's client takes a file only as a setting of the whole client. So these requests have one of their own, and it
  # keeps no connection for the next request.
  defp way(url) do
    uri = URI.parse(url)

    case SocketFile.of(uri) do
      nil ->
        {url, :default}

      file ->
        :inets.start(:httpc, profile: SocketFile)
        options = [ipfamily: :local, unix_socket: to_charlist(file), keep_alive_timeout: 0]
        :ok = :httpc.set_options(options, SocketFile)
        {URI.to_string(%{uri | scheme: "http", host: "localhost", port: 80}), SocketFile}
    end
  end

  defp json(body) do
    case Jason.decode(body) do
      {:ok, json} -> json
      {:error, _not_json} -> nil
    end
  end
end
