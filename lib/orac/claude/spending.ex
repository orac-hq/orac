defmodule Orac.Claude.Spending do
  @moduledoc """
  What Claude has cost today, for the whole house. All costs are as `Orac.Claude.Prices` counts them.

  A process that asks Claude calls `begin/4` before each request, and `done/1` after it. The cost of its text is in the sum at once, and
  the cost of the longest answer is set aside meanwhile. So a hundred requests at the same moment cannot pass the limit of a day together.
  Only the last one that goes out can.

  While the answer comes, the process says with `add/2` what that costs. So an answer that a person stops counts too, up to its last
  word. But the API says only at the end how long Claude thought, so that part of such an answer is not in the sum.

  A day begins at midnight by the clock of the house (`Orac.Clock`).

  The sum is in a file, so a new start of Orac goes on with it. Orac writes it there when a process that asked Claude has
  ended, and when Orac stops.
  """

  use GenServer

  require Logger

  alias Orac.Claude.Prices
  alias Orac.{Clock, PrivateFile}

  # `asking` has each process that has asked Claude, with what is set aside for its answer.
  defstruct [:file, :date, :day, sum: 0, asking: %{}]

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
  def today(spending \\ __MODULE__), do: Orac.call(spending, :today)

  @doc """
  Whether a request of the calling process can go out. `text` is what its text costs, and `longest` is what the longest answer costs.

  With `:limit`, Claude has cost as much today as it may (`limit`). With `:others`, the answers that are on their way can cost the rest
  of it. That is over when one of them ends. `today` and `aside` are the two costs then.
  """
  @spec begin(GenServer.server(), Prices.cost(), Prices.cost(), limit :: Prices.cost()) ::
          :ok | {:limit | :others, today :: Prices.cost(), aside :: Prices.cost()}
  def begin(spending, text, longest, limit),
    do: Orac.call(spending, {:begin, text, longest, limit})

  @doc "The request of the calling process is over, so nothing is set aside for it any more. The end of the process says the same."
  @spec done(GenServer.server()) :: :ok
  def done(spending), do: GenServer.cast(spending, {:done, self()})

  @doc """
  Adds this cost to the sum. The process that asks Claude has to call this itself. The cost is below zero when that
  process has said too much before.
  """
  @spec add(GenServer.server(), Prices.cost()) :: :ok
  def add(spending \\ __MODULE__, cost), do: GenServer.cast(spending, {:add, self(), cost})

  @doc "The day of the house."
  @spec date() :: Date.t()
  def date, do: NaiveDateTime.to_date(Clock.now())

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

  def handle_call({:begin, text, longest, limit}, {asking, _tag}, state) do
    state = on_its_day(state)
    aside = state.asking |> Map.values() |> Enum.sum()

    cond do
      state.sum >= limit -> {:reply, {:limit, state.sum, aside}, state}
      state.sum + aside >= limit -> {:reply, {:others, state.sum, aside}, state}
      true -> {:reply, :ok, state |> watch(asking, longest) |> grow(text)}
    end
  end

  @impl true
  def handle_cast({:add, asking, cost}, state) do
    aside = Map.get(state.asking, asking, 0)
    {:noreply, state |> on_its_day() |> watch(asking, aside) |> grow(cost)}
  end

  def handle_cast({:done, asking}, state), do: {:noreply, watch(state, asking, 0)}

  @impl true
  def handle_info({:DOWN, _ref, :process, asking, _reason}, state),
    do: {:noreply, write(%{state | asking: Map.delete(state.asking, asking)})}

  @impl true
  def terminate(_reason, state), do: if(state.asking != %{}, do: write(state))

  defp watch(%{asking: all} = state, asking, aside) do
    if not is_map_key(all, asking), do: Process.monitor(asking)
    %{state | asking: Map.put(all, asking, aside)}
  end

  # An answer can come over midnight. Then a cost below zero can be about the day before.
  defp grow(state, cost), do: %{state | sum: max(state.sum + cost, 0)}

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
