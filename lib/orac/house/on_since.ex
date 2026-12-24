defmodule Orac.House.OnSince do
  @moduledoc """
  Keeps since when each light and each plug is on, in a file. So an electric blanket gets no more time from a new start of
  Orac.

  The house has these moments itself, and it says each change here. The disk can be slow, and only this process waits for
  it. So no push of a person does.
  """

  use GenServer, shutdown: 30_000

  require Logger

  alias Orac.House.OnOff
  alias Orac.PrivateFile

  @doc """
  Starts the process.

  - `:file`: where the moments are.
  - `:name`: the name of this process, for a test that has one of its own.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @doc "The moments as the house said them last, also before this start of Orac."
  @spec all(GenServer.server()) :: OnOff.on_since()
  def all(server \\ __MODULE__), do: GenServer.call(server, :all)

  @doc "Takes in the moments of now."
  @spec keep(GenServer.server(), OnOff.on_since()) :: :ok
  def keep(server \\ __MODULE__, on_since), do: GenServer.cast(server, {:keep, on_since})

  @impl true
  def init(opts) do
    # So Orac writes the last change down before it stops, also on a slow disk.
    Process.flag(:trap_exit, true)
    file = Keyword.fetch!(opts, :file)
    {:ok, %{file: file, on_since: read(file)}}
  end

  @impl true
  def handle_call(:all, _from, state), do: {:reply, state.on_since, state}

  @impl true
  def handle_cast({:keep, on_since}, state) do
    write(state.file, on_since)
    {:noreply, %{state | on_since: on_since}}
  end

  defp read(file) do
    with {:ok, text} <- File.read(file),
         {:ok, %{} = moments} <- Jason.decode(text),
         {:ok, on_since} <- moments(moments) do
      on_since
    else
      # Nothing was on yet.
      {:error, :enoent} ->
        %{}

      wrong ->
        Logger.error(
          "Orac cannot read since when each thing is on, so it takes what Home Assistant says. #{file}: #{inspect(wrong)}"
        )

        %{}
    end
  end

  defp moments(moments) do
    Enum.reduce_while(moments, {:ok, %{}}, fn {entity, text}, {:ok, on_since} ->
      case is_binary(text) and DateTime.from_iso8601(text) do
        {:ok, moment, _offset} -> {:cont, {:ok, Map.put(on_since, entity, moment)}}
        _no_moment -> {:halt, {:no_moment, entity, text}}
      end
    end)
  end

  # With a disk that takes nothing, the house still knows the moments until Orac stops.
  defp write(file, on_since) do
    PrivateFile.write!(file, Jason.encode!(on_since))
  rescue
    error in [File.Error, File.RenameError] ->
      Logger.error(
        "Orac cannot write down since when each thing is on, so a new start forgets it. #{Exception.message(error)}"
      )
  end
end
