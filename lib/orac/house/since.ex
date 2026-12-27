defmodule Orac.House.Since do
  @moduledoc """
  Keeps since when each light and each plug is on, and since when Orac has muted a speaker, in a file. So an electric blanket
  gets no more time from a new start of Orac, and a television does not stay silent after one.

  The house has these moments itself, and it says each change here. The disk can be slow, and only this process waits for
  it. So no push of a person does.
  """

  use GenServer, shutdown: 30_000

  require Logger

  alias Orac.PrivateFile

  @typedoc "The moment of each light and each plug that is on, and of each speaker that Orac has muted."
  @type moments :: %{(entity :: String.t()) => DateTime.t()}

  @doc """
  Starts the process.

  - `:file`: where the moments are.
  - `:name`: the name of this process, for a test that has one of its own.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @doc "The moments as the house said them last, also before this start of Orac."
  @spec all(GenServer.server()) :: moments()
  def all(server \\ __MODULE__), do: Orac.call(server, :all)

  @doc "Takes in the moments of now."
  @spec keep(GenServer.server(), moments()) :: :ok
  def keep(server \\ __MODULE__, moments), do: GenServer.cast(server, {:keep, moments})

  @impl true
  def init(opts) do
    # So Orac writes the last change down before it stops, also on a slow disk.
    Process.flag(:trap_exit, true)
    file = Keyword.fetch!(opts, :file)
    {:ok, %{file: file, moments: read(file)}}
  end

  @impl true
  def handle_call(:all, _from, state), do: {:reply, state.moments, state}

  @impl true
  def handle_cast({:keep, moments}, state) do
    write(state.file, moments)
    {:noreply, %{state | moments: moments}}
  end

  defp read(file) do
    with {:ok, text} <- File.read(file),
         {:ok, %{} = texts} <- Jason.decode(text),
         {:ok, moments} <- moments(texts) do
      moments
    else
      # Nothing was on yet, and nothing was muted.
      {:error, :enoent} ->
        %{}

      wrong ->
        Logger.error(
          "Orac cannot read since when each thing is on, so it takes what Home Assistant says. #{file}: #{inspect(wrong)}"
        )

        %{}
    end
  end

  defp moments(texts) do
    Enum.reduce_while(texts, {:ok, %{}}, fn {entity, text}, {:ok, moments} ->
      case is_binary(text) and DateTime.from_iso8601(text) do
        {:ok, moment, _offset} -> {:cont, {:ok, Map.put(moments, entity, moment)}}
        _no_moment -> {:halt, {:no_moment, entity, text}}
      end
    end)
  end

  # With a disk that takes nothing, the house still knows the moments until Orac stops.
  defp write(file, moments) do
    PrivateFile.write!(file, Jason.encode!(moments))
  rescue
    error in [File.Error, File.RenameError] ->
      Logger.error(
        "Orac cannot write down since when each thing is on, so a new start forgets it. #{Exception.message(error)}"
      )
  end
end
