defmodule OracWeb.TrustLinkTest do
  use ExUnit.Case, async: true

  alias Orac.TestPhone
  alias OracWeb.{QrCode, ThisHouse, TrustLink}

  # As long as each code is (`Orac.Phones`).
  @code "AAAAAAAAAAAAAAAAAAAAAA"

  defp words(link) do
    %URI{scheme: "com.geodica.orac", host: "trust", query: query} = URI.parse(link)
    URI.decode_query(query)
  end

  test "success: it names this house, its address and the code" do
    assert @code |> TrustLink.new("http://192.168.77.5:4650") |> words() ==
             %{"house" => ThisHouse.about().id, "at" => "192.168.77.5:4650", "code" => @code}
  end

  test "success: with no address at home, the app looks for the house by itself" do
    assert @code |> TrustLink.new(nil) |> words() ==
             %{"house" => ThisHouse.about().id, "code" => @code}
  end

  test "invariant: it has the form that the app takes apart" do
    links = TestPhone.by_apple()["links"]
    assert Enum.map(links, &Map.has_key?(&1, "at")) == [true, false]

    for %{"code" => code, "house" => house, "link" => link} = example <- links do
      at = example["at"]
      made = TrustLink.new(code, at && "http://" <> at)
      assert String.replace(made, ThisHouse.about().id, house) == link
    end
  end

  test "invariant: each link fits into a QR code, and only a very long name of the computer is left out" do
    links =
      for letters <- 1..63,
          do: TrustLink.new(@code, "http://#{String.duplicate("a", letters)}.local:4650")

    assert Enum.all?(links, &(byte_size(&1) <= QrCode.holds()))
    {short, long} = Enum.split_while(links, &(&1 =~ "at="))
    assert short |> List.first() |> words() |> Map.fetch!("at") == "a.local:4650"
    refute Enum.any?(long, &(&1 =~ "at="))
    # A name that a person would give to a computer is in the first part.
    assert length(short) > String.length("the-computer-under-the-stairs")
  end
end
