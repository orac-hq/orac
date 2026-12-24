defmodule OracWeb.ErrorJSON do
  @moduledoc "What a program gets when a request for JSON fails: the name of the fault, eg `Not Found`."

  def render(template, _assigns) do
    %{errors: %{detail: Phoenix.Controller.status_message_from_template(template)}}
  end
end
