defmodule Orac.JsonRequest do
  @moduledoc """
  One request over HTTP, with JSON in the answer.

  It goes to that one address and to no other, because a request can carry a secret.
  """

  @options [connect_timeout: 3_000, timeout: 10_000, autoretry: 0, autoredirect: false]

  @typedoc "The body of a request, as the fields of a form or as JSON."
  @type body :: {:form, map()} | {:json, map()}

  @typedoc "The status and the JSON of an answer. It is `nil` when the answer is something else."
  @type answer :: {:ok, {status :: pos_integer(), json :: term()}} | {:error, term()}

  @spec get(String.t(), [{String.t(), String.t()}]) :: answer()
  def get(url, headers \\ []), do: send_out(:get, {to_charlist(url), headers(headers)})

  @spec post(String.t(), body(), [{String.t(), String.t()}]) :: answer()
  def post(url, body, headers \\ [])

  def post(url, {:form, fields}, headers) do
    type = ~c"application/x-www-form-urlencoded"
    send_out(:post, {to_charlist(url), headers(headers), type, URI.encode_query(fields)})
  end

  def post(url, {:json, json}, headers) do
    type = ~c"application/json"
    send_out(:post, {to_charlist(url), headers(headers), type, Jason.encode!(json)})
  end

  defp headers(headers),
    do: for({name, value} <- headers, do: {to_charlist(name), to_charlist(value)})

  defp send_out(method, request) do
    with {:ok, {{_version, status, _words}, _headers, body}} <-
           :httpc.request(method, request, @options, body_format: :binary),
         do: {:ok, {status, json(body)}}
  end

  defp json(body) do
    case Jason.decode(body) do
      {:ok, json} -> json
      {:error, _not_json} -> nil
    end
  end
end
