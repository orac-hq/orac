# What the drawing scripts share: a part of a page without what only the app needs, the style sheet of the app for a screen
# that is a box on a larger page, and the file of a picture.

defmodule Orac.Artboard do
  @moduledoc "A picture of a page, as a web page of its own."

  @doc """
  A part of a page without what only the app needs. The name of the screen stays, because its colours come from that. So
  does the state of a thing, because its switch shows it.
  Each attribute gets a value, because the page that shows the pictures wants one.
  """
  def clean(html) do
    Regex.replace(~r/<[a-z][^>]*>/, String.replace(html, ~r/<!--.*?-->/s, ""), fn tag ->
      tag
      |> String.replace(
        ~r/ (id|ontouchstart|data-(codes|repeats|room)|(data-)?phx-[\w-]+)(="[^"]*")?(?=[ >])/,
        ""
      )
      |> String.replace(~r/ (disabled|hidden)(?=[ >])/, ~s| \\1="{{ true }}"|)
      |> String.replace(~r/ data-ring(?=[ >])/, ~s| data-ring="true"|)
    end)
  end

  @doc """
  The style sheet of the app, and `more` after it. Here a screen is a box on a larger page. So what the app asks of the
  window of the browser, this style sheet asks of that box.
  """
  def stylesheet(more \\ "") do
    css =
      "priv/static/assets/css/app.css"
      |> File.read!()
      |> Kernel.<>(more)
      |> String.replace(~r/@font-face \{.*?\}/s, "")
      |> String.replace("@media (width", "@container screen (width")
      |> String.replace(":root:has(", ".screen:has(")

    css <>
      """
      html { font-size: 16px; }
      body { height: auto; overflow: visible; }
      .screen { container: screen / size; position: relative; overflow: hidden; }
      .screen > .frame { position: absolute; inset: 0; height: auto; }

      /* On an iPhone, the strip of the clock is black on every page. */
      .phone { background: var(--color-ink); }
      .phone > .frame { inset: 47px 0 0; padding-bottom: 34px; }

      /* In a picture that stands still, the lamp of an activity that starts is lit. */
      .lamps > :first-child { background-color: var(--color-yellow); }
      @media (prefers-reduced-motion: reduce) { .lamps > * { animation: none; } }
      """
  end

  @doc "The file of a picture."
  def document(title, {w, h}, body) do
    """
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <title>#{title}</title>
    <script src="./support.js"></script>
    <link rel="stylesheet" href="screens.css">
    </head>
    <body>
    <x-dc>
    <helmet>
    <link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@500;600;700&amp;family=Space+Grotesk:wght@700&amp;display=swap">
    <style>
    body{margin:0}
    </style>
    </helmet>
    #{with_logo(body)}
    </x-dc>
    <script type="text/x-dc" data-dc-script data-props='{"$preview":{"width":#{w},"height":#{h}}}'>
    class Component extends DCLogic {
    renderVals() {
    return {};
    }
    }
    </script>
    </body>
    </html>
    """
  end

  # Only the app serves this file, so a picture has the logo in itself.
  defp with_logo(body) do
    logo = "/images/logo-on-dark.svg"
    svg = File.read!("priv/static" <> logo)
    String.replace(body, logo, "data:image/svg+xml;base64," <> Base.encode64(svg))
  end
end
