defmodule OracWeb.Offer do
  @moduledoc """
  The text with which a phone asks for the picture of a camera. Its form is SDP (RFC 8866), and the app gets it from WebKit.

  With such a text, a phone can also send something to a camera, eg a sound to its loudspeaker. Orac changes nothing at a camera.
  So it passes only an offer of a phone that receives.
  """

  @doc """
  Whether a phone with this offer sends nothing.

  Other programs read the offer after Orac, and each of them reads a text with a mistake in its own way. So here it has to be
  exactly as WebKit writes it. Each line is a letter, `=` and plain signs, with the same end. Each part says that it only receives,
  because a part that says nothing would send too. Only a channel for data (`m=application`) has no such line.
  """
  @spec only_receives?(term()) :: boolean()
  def only_receives?("v=0\r\n" <> _more = offer) do
    offer =~ ~r/\A(?:[a-z]=[\x20-\x7E]*\r\n)+\z/ and
      not (offer =~ ~r/sendrecv|sendonly/i) and
      Enum.all?(parts(offer), &receives?/1)
  end

  def only_receives?(_no_offer), do: false

  # What stands before the first part is about the whole offer.
  defp parts(offer), do: offer |> String.split("\r\nm=") |> tl()

  defp receives?("application " <> channel),
    do: channel =~ ~r/\A\d+ UDP\/DTLS\/SCTP webrtc-datachannel\r\n/

  defp receives?(part),
    do: part |> String.split("\r\n") |> Enum.any?(&(&1 in ["a=recvonly", "a=inactive"]))
end
