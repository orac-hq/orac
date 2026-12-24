defmodule Orac.SocketFile do
  @moduledoc """
  A file through which a server on this computer talks, in place of a port.

  In an address, it has the place of the name of the computer, eg `http+unix://%2Frun%2Fserver.sock/info`. Other programs
  write such an address in the same way.
  """

  @doc "The beginning of each address behind that file, for `http` or for `ws`."
  @spec address(String.t(), Path.t()) :: String.t()
  def address(scheme, file), do: "#{scheme}+unix://#{URI.encode_www_form(file)}"

  @doc "The file in an address, or `nil` when the address leads to a computer."
  @spec of(URI.t()) :: Path.t() | nil
  def of(%URI{scheme: scheme, host: host}) do
    if String.ends_with?(scheme, "+unix"), do: URI.decode_www_form(host)
  end
end
