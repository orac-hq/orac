defmodule OracWeb.OfferTest do
  use ExUnit.Case, async: true

  alias OracWeb.Offer

  # The lines that count here of an offer that WebKit makes for the app, with the channel for data that some cameras need.
  @offer [
    "v=0",
    "s=-",
    "a=group:BUNDLE 0 1 2",
    "m=audio 9 UDP/TLS/RTP/SAVPF 111",
    "a=extmap:2 http://www.webrtc.org/experiments/rtp-hdrext/abs-send-time",
    "a=recvonly",
    "m=video 9 UDP/TLS/RTP/SAVPF 96",
    "a=recvonly",
    "a=rtpmap:96 H264/90000",
    "m=application 9 UDP/DTLS/SCTP webrtc-datachannel",
    "a=sctp-port:5000"
  ]

  test "success: a phone that only receives" do
    assert Offer.only_receives?(text(@offer))
  end

  test "success: a phone that wants no sound" do
    assert Offer.only_receives?(text(with_the_sound("a=inactive")))
  end

  test "failure: a phone that would send a sound" do
    for line <- ["a=sendrecv", "a=sendonly", "a=SendRecv"] do
      refute Offer.only_receives?(text(with_the_sound(line)))

      refute Offer.only_receives?(
               text(@offer ++ ["m=audio 9 UDP/TLS/RTP/SAVPF 111", line, "a=recvonly"])
             )
    end
  end

  # Such a part sends too.
  test "failure: a part that does not say what it does" do
    refute Offer.only_receives?(text(with_the_sound("a=mid:0")))
    refute Offer.only_receives?(text(["v=0", "a=recvonly", "m=audio 9 UDP/TLS/RTP/SAVPF 111"]))
    refute Offer.only_receives?(text(@offer ++ ["m=application 9 UDP/TLS/RTP/SAVPF 96"]))
  end

  # Another program can find a line in it that Orac does not see, or the other way round.
  test "failure: a text in another form" do
    for line <- [
          "a=recvonly ",
          " a=recvonly",
          "A=recvonly",
          "a=recvonly\rx",
          "a=x\na=recvonly",
          "a=recvonly\0",
          "a=recvonly\r\n",
          "recvonly"
        ] do
      refute Offer.only_receives?(text(with_the_sound(line)))
    end

    refute Offer.only_receives?(Enum.join(@offer, "\n"))
    refute Offer.only_receives?(Enum.join(@offer, "\r\n"))
    refute Offer.only_receives?(text(tl(@offer)))
  end

  test "failure: what is no text" do
    for no_offer <- [nil, "", 7, [], %{}], do: refute(Offer.only_receives?(no_offer))
  end

  # The part for the sound is the first one, and this line takes the place of the one that says that it only receives.
  defp with_the_sound(line),
    do: List.replace_at(@offer, Enum.find_index(@offer, &(&1 == "a=recvonly")), line)

  defp text(lines), do: Enum.map_join(lines, &(&1 <> "\r\n"))
end
