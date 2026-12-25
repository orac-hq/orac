defmodule Orac.Voice.OldSounds do
  @moduledoc """
  Lets Home Assistant delete the sound of old answers, once each night.

  Home Assistant keeps the sound of every sentence that a voice assistant has said there, so that it can say the same one again
  at once. It does not delete one by itself. A person sets for how many days such a sound stays (`Orac.Settings`), and the days
  count from the last time that somebody heard it. This is so for all sentences of Home Assistant, and not only for those of Orac.

  The words that a person has said are in the log of the app that wrote them down, and Orac cannot delete them there. A program
  of the owner can do that. For such a one, the number of days stands in a small file of its own. So that program never has to
  open the settings of Orac, which also have the key for Claude.

  While Home Assistant does not give Orac its settings, Orac deletes nothing, and the file stays as it is. A person may have
  chosen a longer time than the one of a new house.
  """

  use GenServer

  require Logger

  alias Orac.{Clock, HomeAssistant, PrivateFile, Settings}

  # What each new house starts with, and what a person can choose. The page of the app in Home Assistant has the same numbers
  # (packaging/app/app.yaml).
  @new_house 90
  @most 3650

  # Nobody speaks then, as a rule.
  @night ~T[03:30:00]

  # Home Assistant says this when nothing speaks there. So there is no sound that could be old.
  @nothing_speaks "Service tts.clear_cache not found."

  @doc """
  Starts the process.

  - `:file`: where the number of days stands for another program.
  - `:days`, `:ask`, `:now` and `:clock`: for a test. The last one sends this process a message after a time.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)

  @doc "For how many days a sound stays, as a person has set it."
  @spec days() :: {:ok, pos_integer()} | :not_known
  def days do
    case Settings.look_up("voice_days") do
      {:ok, days} -> {:ok, number(days)}
      :not_set -> {:ok, @new_house}
      :not_known -> :not_known
    end
  end

  defp number(days) when days in 1..@most, do: days

  defp number(text) when is_binary(text) do
    case Integer.parse(text) do
      {days, ""} when days in 1..@most -> days
      _another_text -> no_number(text)
    end
  end

  defp number(other), do: no_number(other)

  defp no_number(value) do
    Logger.warning(
      "The sound of the voice stays for a number of days from 1 to #{@most}, and not for #{inspect(value)}. " <>
        "So it is #{@new_house}"
    )

    @new_house
  end

  @impl true
  def init(opts) do
    state = %{
      file: Keyword.fetch!(opts, :file),
      days: Keyword.get(opts, :days, &days/0),
      ask: Keyword.get(opts, :ask, &HomeAssistant.ask/2),
      now: Keyword.get(opts, :now, &Clock.now/0),
      clock: Keyword.get(opts, :clock, &Process.send_after(self(), &1, &2))
    }

    {:ok, state, {:continue, :start}}
  end

  @impl true
  def handle_continue(:start, state) do
    with {:ok, days} <- state.days.(), do: write(state.file, days)
    {:noreply, wait(state, state.now.())}
  end

  # A new number counts from the next night on.
  @impl true
  def handle_info(:night, state) do
    with {:ok, days} <- state.days.() do
      write(state.file, days)
      delete(state, days)
    end

    # So this night does not come twice when the clocks go back an hour.
    {:noreply, wait(state, NaiveDateTime.add(state.now.(), 12, :hour))}
  end

  # Until the first night after this moment.
  defp wait(state, moment) do
    night = NaiveDateTime.new!(NaiveDateTime.to_date(moment), @night)
    before? = NaiveDateTime.compare(moment, night) == :lt
    night = if before?, do: night, else: NaiveDateTime.add(night, 1, :day)
    state.clock.(:night, NaiveDateTime.diff(night, state.now.(), :millisecond))
    state
  end

  # Without the number of days, Home Assistant deletes every sound.
  defp delete(state, days) do
    fields = %{domain: "tts", service: "clear_cache", service_data: %{days: days}}

    case state.ask.("call_service", fields) do
      # Most homes have this action, also those where nothing speaks. So the normal log has no line for it.
      {:ok, _done} ->
        Logger.debug(
          "Home Assistant has deleted the sound of each sentence that nobody has heard for #{days} days"
        )

      {:error, @nothing_speaks} ->
        :ok

      {:error, trouble} ->
        Logger.warning(
          "The old sounds of the voice are still there, and Orac asks again in the next night. #{HomeAssistant.why(trouble)}"
        )
    end
  end

  defp write(file, days) do
    PrivateFile.write!(file, "#{days}\n")
  rescue
    error in [File.Error, File.RenameError] ->
      Logger.error(
        "Orac cannot write down for how many days the sound of the voice stays. #{Exception.message(error)}"
      )
  end
end
