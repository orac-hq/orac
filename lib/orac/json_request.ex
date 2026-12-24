defmodule Orac.JsonRequest do
  @moduledoc """
  One request over HTTP, with JSON in the answer.

  It goes to that one address and to no other, because a request can carry a secret.

  A server on this computer can listen on a file in place of a port (Orac.SocketFile).
  """

  alias Orac.SocketFile

  @options [connect_timeout: 3_000, timeout: 10_000, autoretry: 0, autoredirect: false]

  @typedoc "The body of a request, as the fields of a form or as JSON."
  @type body :: {:form, map()} | {:json, map()}

  @typedoc "The status and the JSON of an answer. It is `nil` when the answer is something else."
  @type answer :: {:ok, {status :: pos_integer(), json :: term()}} | {:error, term()}

  @spec get(String.t(), [{String.t(), String.t()}]) :: answer()
  def get(url, headers \\ []), do: send_out(:get, url, headers, [])

  @spec post(String.t(), body(), [{String.t(), String.t()}]) :: answer()
  def post(url, body, headers \\ [])

  def post(url, {:form, fields}, headers) do
    type = ~c"application/x-www-form-urlencoded"
    send_out(:post, url, headers, [type, URI.encode_query(fields)])
  end

  def post(url, {:json, json}, headers),
    do: send_out(:post, url, headers, [~c"application/json", Jason.encode!(json)])

  defp send_out(method, url, headers, body) do
    {url, client} = way(url)
    headers = for {name, value} <- headers, do: {to_charlist(name), to_charlist(value)}
    request = List.to_tuple([to_charlist(url), headers | body])

    with {:ok, {{_version, status, _words}, _headers, body}} <-
           :httpc.request(method, request, @options, [body_format: :binary], client),
         do: {:ok, {status, json(body)}}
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
