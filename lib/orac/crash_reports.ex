defmodule Orac.CrashReports do
  @moduledoc """
  Takes the values out of each report of a crash.

  Such a report has the last message of the process, its state, and the arguments of the function that failed. There
  can be words of a person among them, eg what somebody said to Claude. So the log gets what broke and where, and
  nothing of what the process had in its hands. This holds for every process, because the words go through many of
  them: the connection of the browser, the page, the chat, and the request to Claude.

  The other way into the log is the line for each event of a page. `config/config.exs` names the parameters that have
  their values there.
  """

  @doc "Puts this into the log. Call it before anybody can say anything."
  @spec install() :: :ok
  def install do
    # It has to be the last filter. The one of Elixir finds the reason of a crash, and puts it into the metadata.
    # Erlang puts a filter that somebody adds in front of the others.
    %{filters: filters} = :logger.get_primary_config()
    others = List.keydelete(filters, __MODULE__, 0)
    :logger.set_primary_config(:filters, others ++ [{__MODULE__, {&__MODULE__.filter/2, []}}])
  end

  @doc "The filter, as the log calls it for each of its events."
  @spec filter(:logger.log_event(), term()) :: :logger.log_event()
  def filter(%{meta: %{crash_reason: {reason, stacktrace}} = meta} = event, _no_options) do
    text = "#{who(meta)} crashed: #{what(reason)}\n#{where(stacktrace)}"
    %{event | msg: {:string, text}, meta: Map.delete(meta, :crash_reason)}
  end

  # A report that Elixir does not know, eg of a process from Erlang.
  def filter(%{msg: {:report, %{label: {_kind, what}}}, meta: meta} = event, _no_options)
      when what in [:terminate, :terminating, :crash],
      do: %{event | msg: {:string, "#{who(meta)} crashed"}}

  def filter(event, _no_options), do: event

  # A process that crashes writes its report itself. For one with no parent, eg from `spawn/1`, Erlang does it.
  defp who(%{pid: pid}) when pid == self() do
    {module, _function, _arity} = :proc_lib.translate_initial_call(pid)
    inspect(module)
  end

  defp who(_meta), do: "A process"

  # The name of an exception, or the first name in the reason of an exit. A name is a part of the code.
  defp what(%exception{}), do: inspect(exception)
  defp what(reason) when is_atom(reason), do: inspect(reason)
  defp what(reason) when is_tuple(reason) and reason != {}, do: reason |> elem(0) |> what()
  defp what(_reason), do: "for a reason that is not in the log"

  defp where(stacktrace) when is_list(stacktrace),
    do: stacktrace |> Enum.map(&without_values/1) |> Exception.format_stacktrace()

  defp where(_no_stacktrace), do: ""

  defp without_values({module, function, arguments, location}) when is_list(arguments),
    do: {module, function, length(arguments), location}

  defp without_values({function, arguments, location}) when is_list(arguments),
    do: {function, length(arguments), location}

  defp without_values(entry), do: entry
end
