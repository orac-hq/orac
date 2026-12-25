defmodule OracWeb.ShadesTest do
  use ExUnit.Case, async: true

  # A room, an activity and a way to another page each have a shade of their own (assets/css/app.css), and a device has the one
  # of the other keys. A person reads the words on all of them, also on a phone in the sun.
  test "invariant: the words are as easy to read on each shade as on the key of a device" do
    for words <- ["paper", "quiet"], shade <- ["room", "activity", "way"] do
      assert contrast(words, shade) >= contrast(words, "brick"), "#{words} on #{shade}"
    end
  end

  # As WCAG 2.2 works it out, for light words on something dark.
  defp contrast(words, shade), do: (light(words) + 0.05) / (light(shade) + 0.05)

  defp light(name) do
    css = File.read!("assets/css/app.css")
    [_line, hex] = Regex.run(~r/--color-#{name}: #([0-9a-f]{6});/, css)

    [red, green, blue] =
      for <<part <- Base.decode16!(hex, case: :lower)>>, do: linear(part / 255)

    0.2126 * red + 0.7152 * green + 0.0722 * blue
  end

  defp linear(part) when part <= 0.04045, do: part / 12.92
  defp linear(part), do: ((part + 0.055) / 1.055) ** 2.4
end
