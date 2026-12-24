defmodule OracWeb.Layouts do
  @moduledoc "The page around the screens: its head, its fonts and its colours."

  use OracWeb, :html

  embed_templates "layouts/*"

  @doc """
  Whether this page shows the made-up house, with which the app runs while nothing is set. Such a page says so on each
  screen, so that nobody takes it for the page of a real house.
  """
  @spec made_up?({module(), keyword()}) :: boolean()
  def made_up?(link \\ Application.fetch_env!(:orac, :home_assistant)),
    do: match?({Orac.HomeAssistant.StandIn, _opts}, link)
end
