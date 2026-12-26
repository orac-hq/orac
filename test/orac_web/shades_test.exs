defmodule OracWeb.ShadesTest do
  use ExUnit.Case, async: true

  # A room, an activity and a way to another page each have a shade of their own (assets/css/app.css), and a device has the one
  # of the other keys. A person reads the words on all of them, also on a phone in the sun.
  test "invariant: the words are as easy to read on each shade as on the key of a device" do
    for words <- ["paper", "quiet"], shade <- ["room", "activity", "way"] do
      assert contrast(words, shade) >= contrast(words, "brick"), "#{words} on #{shade}"
    end
  end

  # The key for a colour of a lamp has that colour. So its word is light on some of them, and dark on the others.
  test "invariant: the word on each key for a colour of a lamp is easy to read" do
    for {colour, words} <- [
          warm: "ink",
          white: "ink",
          cold: "ink",
          red: "paper",
          orange: "ink",
          yellow: "ink",
          green: "paper",
          blue: "paper",
          purple: "paper"
        ] do
      assert contrast(words, key("colour_#{colour}")) >= 4.5, "#{words} on #{colour}"
    end
  end

  # As WCAG 2.2 works it out. It asks for 4.5 or more for words.
  defp contrast(words, shade) do
    [light, dark] = Enum.sort([light(words), light(shade)], :desc)
    (light + 0.05) / (dark + 0.05)
  end

  # The background of a key, as a name of a colour or as the colour itself.
  defp key(name) do
    [_rule, colour] = Regex.run(~r/\.key\[data-key="#{name}"\] \{\s+background: ([^;]+);/, css())
    String.replace(colour, ~r/^var\(--color-(\w+)\)$/, "\\1")
  end

  defp light("#" <> hex) do
    [red, green, blue] =
      for <<part <- Base.decode16!(hex, case: :lower)>>, do: linear(part / 255)

    0.2126 * red + 0.7152 * green + 0.0722 * blue
  end

  defp light(name) do
    [_line, colour] = Regex.run(~r/--color-#{name}: (#[0-9a-f]{6});/, css())
    light(colour)
  end

  defp css, do: File.read!("assets/css/app.css")

  defp linear(part) when part <= 0.04045, do: part / 12.92
  defp linear(part), do: ((part + 0.055) / 1.055) ** 2.4
end
