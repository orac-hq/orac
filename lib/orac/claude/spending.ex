defmodule Orac.Claude.Spending do
  @moduledoc """
  What Claude has cost today, for the whole house. All costs are as `Orac.Claude.Prices` counts them.

  A process that asks Claude reads `today/1` before each request. While the answer comes, it says with `add/2` what that
  costs. So an answer that a person stops counts too, up to its last word. But the API says only at the end how long
  Claude thought, so that part of such an answer is not in the sum.

  A day begins at midnight in the time zone of the house. Inside Home Assistant OS, Orac gets that zone from Home
  Assistant. On Docker, it is in the variable `TZ`.

  The sum is in a file, so a new start of Orac goes on with it. Orac writes it there when a process that asked Claude has
  ended, and when Orac stops.
  """

  use GenServer

  require Logger

  alias Orac.Claude.Prices
  alias Orac.PrivateFile

  defstruct [:file, :date, :day, sum: 0, asking: MapSet.new()]

  @doc """
  Starts the count.

  - `:file`: where the sum is.
  - `:name`: the name of this process, for a test that has a count of its own.
  - `:date`: a function that says which day it is. A test can give one.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @doc "What Claude has cost today."
  @spec today(GenServer.server()) :: Prices.cost()
  def today(spending \\ __MODULE__), do: GenServer.call(spending, :today)

  @doc """
  Adds this cost to the sum. The process that asks Claude has to call this itself. The cost is below zero when that
  process has said too much before.
  """
  @spec add(GenServer.server(), Prices.cost()) :: :ok
  def add(spending \\ __MODULE__, cost), do: GenServer.cast(spending, {:add, self(), cost})

  @doc "The day of the house."
  @spec date() :: Date.t()
  def date, do: :calendar.local_time() |> elem(0) |> Date.from_erl!()

  @impl true
  def init(opts) do
    # So Orac writes the sum down before it stops.
    Process.flag(:trap_exit, true)

    state = %__MODULE__{
      file: Keyword.fetch!(opts, :file),
      date: Keyword.get(opts, :date, &date/0)
    }

    {:ok, state |> read() |> on_its_day()}
  end

  @impl true
  def handle_call(:today, _from, state) do
    state = on_its_day(state)
    {:reply, state.sum, state}
  end

  # An answer can come over midnight. Then a cost below zero can be about the day before.
  @impl true
  def handle_cast({:add, asking, cost}, state) do
    state = on_its_day(state)
    if asking not in state.asking, do: Process.monitor(asking)
    {:noreply, %{state | sum: max(state.sum + cost, 0), asking: MapSet.put(state.asking, asking)}}
  end

  @impl true
  def handle_info({:DOWN, _ref, :process, asking, _reason}, state),
    do: {:noreply, write(%{state | asking: MapSet.delete(state.asking, asking)})}

  @impl true
  def terminate(_reason, state), do: if(MapSet.size(state.asking) > 0, do: write(state))

  defp on_its_day(%{day: day} = state) do
    case state.date.() do
      ^day ->
        state

      today ->
        if state.sum > 0, do: Logger.info("Claude cost #{Prices.words(state.sum)} on #{day}")
        %{state | day: today, sum: 0}
    end
  end

  defp read(state) do
    with {:ok, text} <- File.read(state.file),
         {:ok, %{"day" => day, "billionths_of_a_dollar" => sum}}
         when is_binary(day) and is_integer(sum) and sum >= 0 <- Jason.decode(text),
         {:ok, day} <- Date.from_iso8601(day) do
      %{state | day: day, sum: sum}
    else
      # Nobody has asked Claude yet.
      {:error, :enoent} ->
        state

      wrong ->
        Logger.error(
          "Orac cannot read what Claude has cost today, so it counts from 0 again. #{state.file}: #{inspect(wrong)}"
        )

        state
    end
  end

  # With a disk that takes nothing, the count goes on in memory.
  defp write(state) do
    :ok =
      PrivateFile.write!(
        state.file,
        Jason.encode!(%{day: state.day, billionths_of_a_dollar: state.sum})
      )

    state
  rescue
    error in [File.Error, File.RenameError] ->
      Logger.error(
        "Orac cannot write down what Claude has cost today, so a new start forgets it. #{Exception.message(error)}"
      )

      state
  end
end
