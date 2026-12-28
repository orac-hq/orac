defmodule OracWeb.Layouts do
  @moduledoc """
  The page around the screens: its head, its fonts and its colours.

  `root.html.heex` stands around each live page. It also has what the scripts need before the live link is there: where that link
  is, which house this is (`OracWeb.ThisHouse`), and whether a person has opened the page by hand (`OracWeb.ByHand`).
  """

  use OracWeb, :html

  alias Orac.HomeAssistant
  alias OracWeb.Doors

  embed_templates "layouts/*"

  @doc """
  A whole page, with its fonts and its colours. `head` is what else it needs there.

  It has nothing of the house. So it also stands around the page that comes when the house gives no answer
  (`OracWeb.ErrorHTML`).
  """
  slot :head, required: true
  slot :inner_block, required: true

  def page(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en" class={Doors.inside?() && "in-home-assistant"}>
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <meta name="theme-color" content="#0B0E0F" />
        <link rel="icon" type="image/svg+xml" href={~p"/images/icon.svg"} />
        <link rel="preload" href={~p"/fonts/Inter.woff2"} as="font" type="font/woff2" crossorigin />
        <link
          rel="preload"
          href={~p"/fonts/SpaceGrotesk.woff2"}
          as="font"
          type="font/woff2"
          crossorigin
        />
        <link phx-track-static rel="stylesheet" href={~p"/assets/css/app.css"} />
        {render_slot(@head)}
      </head>
      <%!-- An iPhone tells a page that a finger went down only if the page listened for one before its first
            drawing. The script that listens (assets/js/hands.js) starts later. Without this empty listener the
            page gets the click alone, and nobody can hold a key. --%>
      <body
        onpointerdown=""
        class="touch-manipulation overscroll-none bg-(--ground) font-sans font-semibold text-paper select-none"
      >
        {render_slot(@inner_block)}
      </body>
    </html>
    """
  end
end
