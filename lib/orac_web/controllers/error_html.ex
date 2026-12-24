defmodule OracWeb.ErrorHTML do
  @moduledoc "What a browser gets when a request fails: the name of the fault, eg `Not Found`."

  use OracWeb, :html

  def render(template, _assigns) do
    Phoenix.Controller.status_message_from_template(template)
  end
end
