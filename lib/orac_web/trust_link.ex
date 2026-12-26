defmodule OracWeb.TrustLink do
  @moduledoc """
  The link that opens the native app on this house, with the code that makes a phone a trusted one (`Orac.Phones`). It stands in
  a QR code on the page, eg `com.geodica.orac://trust?house=…&at=192.168.77.5%3A4650&code=…`.

  - `house`: the id of this house (`OracWeb.ThisHouse`). The app asks for it at the address first.
  - `at`: the address of Orac's own port. It is not there when a person has opened Home Assistant under a name that is not for
    the home network alone, or under a very long one. Then the app looks for the house by itself.
  - `code`: the app never sends it. It proves only that it knows the code.

  The app takes these words apart in `App/TrustLink.swift`. An older app must still find what it knows here, so no word gets
  another meaning.
  """

  alias OracWeb.{QrCode, ThisHouse}

  # The app says to the phone that links with this word are for it (native/apple/Orac/App/Info.plist).
  @scheme "com.geodica.orac"

  @doc "`address` is as `OracWeb.Doors.address/1` gives it."
  @spec new(code :: String.t(), address :: String.t() | nil) :: String.t()
  def new(code, nil), do: link(code: code)

  def new(code, "http://" <> at) do
    link = link(at: at, code: code)
    if byte_size(link) <= QrCode.holds(), do: link, else: new(code, nil)
  end

  defp link(words),
    do: "#{@scheme}://trust?#{URI.encode_query([house: ThisHouse.about().id] ++ words)}"
end
