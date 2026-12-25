defmodule Orac.KeptTexts do
  @moduledoc """
  Whether Home Assistant keeps the texts that people type on a TV.

  It writes each command into its database, with the text in it, and keeps it for 10 days. Its backups have it too. Such a
  text can be a password. Orac cannot stop that, but `lines/0` can, in the configuration of Home Assistant. Orac cannot see
  them there. So an administrator says that they are in (`stopped/1`), and until then the pages say what happens to a text.

  The made-up house has no Home Assistant, so nobody keeps a text there.
  """

  alias Orac.Files.Step
  alias Orac.HomeAssistant.StandIn

  @typedoc "Where Orac writes the answer down: its own folder, or `nil` in the made-up house."
  @type folder :: Path.t() | nil

  @doc "The folder of this Orac. It is `nil` in the made-up house, where nobody keeps a text."
  @spec folder() :: folder()
  def folder do
    case Application.fetch_env!(:orac, :home_assistant) do
      {StandIn, _options} -> nil
      _a_real_one -> Application.fetch_env!(:orac, :data)
    end
  end

  @doc "Whether Home Assistant still keeps them, as far as an administrator has said."
  @spec kept?(folder()) :: boolean()
  def kept?(folder \\ folder())
  def kept?(nil), do: false
  def kept?(folder), do: not File.exists?(answer(folder))

  @doc """
  The lines for the file `configuration.yaml` of Home Assistant. They count from its next start, and it then writes down no
  command at all.
  """
  @spec lines() :: String.t()
  def lines do
    """
    recorder:
      exclude:
        event_types:
          - call_service
    """
  end

  @doc "An administrator says that the lines are in. Home Assistant can say who that is, and nobody else counts."
  @spec stopped(%{optional(atom()) => term(), administrator?: boolean()}, folder()) ::
          :ok | {:error, :not_allowed | String.t()}
  def stopped(person, folder \\ folder())
  def stopped(%{administrator?: true}, nil), do: :ok

  def stopped(%{administrator?: true}, folder) do
    with :ok <- File.mkdir_p(folder),
         :ok <- File.write(answer(folder), "") do
      :ok
    else
      {:error, reason} -> {:error, "Orac cannot write this down: #{Step.why(reason)}."}
    end
  end

  def stopped(_nobody_with_that_right, _folder), do: {:error, :not_allowed}

  defp answer(folder), do: Path.join(folder, "texts_not_kept")
end
