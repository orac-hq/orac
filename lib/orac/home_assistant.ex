defmodule Orac.HomeAssistant do
  @moduledoc """
  The link to Home Assistant, as `Orac.House.Server` sees it.

  A link takes one action at a time and does not wait for its result. It tells its owner what it
  hears, as `{:home_assistant, event}`:

  - `{:state, entity, report}`: the state of an entity, and `since` when it has that state. The link gives each one before
    `:up`, and then after each change.
  - `{:missing, entity}`: Home Assistant does not have this entity, or not yet, or no more.
  - `:up`: Home Assistant answers, and the owner has heard every state.
  - `:down`: Home Assistant does not answer. The link tries again by itself.
  - `{:done, action}`: Home Assistant is done with the action, and it has no error.
  - `{:refused, action, reason}`: Home Assistant did not take the action. For an error that it did not expect,
    `reason` is `{:unexpected, words}`, and those words can repeat a part of the action.
  - `{:names, names}`: every entity that Home Assistant has, also those of no use here, each with the name that a person
    sees. It comes with the states of all, eg before the first `:up`, and when one of them is new or has another name.
  - `{:inventory, inventory}`: its areas and what is in them, as `Orac.HomeAssistant.Inventory` says. It comes soon after each
    `:up`, and each time Home Assistant has changed its lists, or a thing has another name. Often nothing in it is of use here.
  - `{:region, region}`: its country, its time zone and its language. It comes soon after each `:up`, and when somebody changes
    its settings. Nothing else of these settings comes out of the link. They also have the name of the house, and its place on
    the map.

  Each action brings `:done` or `:refused`, unless the link goes down first.

  Any process can `ask/2` Home Assistant something, and that one waits for the answer. It can also get the `states/1` of rooms
  that the link does not follow, it can use an `intent/3`, eg for a timer, and it can get the `words/3` in a sound. With
  `follow_assistants/0`, it hears when somebody changes a voice assistant.

  There are two such links. `Orac.HomeAssistant.Link` goes to a real Home Assistant. `Orac.HomeAssistant.StandIn` is the
  made-up house: Orac runs with it while nothing is set, and in most of its tests. Each action, each intent and each question
  of `ask/2` has to be on the list in `Orac.HomeAssistant.Allowed` before it goes out.
  """

  require Logger

  alias Orac.HomeAssistant.{Allowed, Registry, StandIn}

  @type action :: %{service: String.t(), entity: String.t(), data: map()}
  @type report :: %{
          required(:state) => String.t(),
          required(:attributes) => %{String.t() => term()},
          optional(:since) => DateTime.t() | nil
        }

  @typedoc """
  Where the house is, and the language of the people in it, eg
  `%{country: "GB", time_zone: "Europe/London", language: "en-GB"}`. A house can have no country.
  """
  @type region :: %{
          country: String.t() | nil,
          time_zone: String.t() | nil,
          language: String.t() | nil
        }

  @typedoc "The report of each entity, by its id."
  @type reports :: %{(entity :: String.t()) => report()}

  @type event ::
          :up
          | :down
          | {:state, String.t(), report()}
          | {:missing, String.t()}
          | {:done, action()}
          | {:refused, action(), term()}
          | {:names, %{String.t() => String.t()}}
          | {:inventory, Orac.HomeAssistant.Inventory.t()}
          | {:region, region()}

  @typedoc """
  Why there is no answer. `:down`: Home Assistant does not answer. `:no_answer_in_time`: a speech-to-text there needs too long for the
  words in a sound. `:not_allowed`: `Orac.HomeAssistant.Allowed` does not have it, so it did not go out. The others are as those of
  `:refused`.
  """
  @type trouble ::
          :down | :no_answer_in_time | :not_allowed | String.t() | {:unexpected, String.t()}

  @type answer :: {:ok, term()} | {:error, trouble()}

  @typedoc """
  Where Home Assistant takes one more connection, and a function that gets a token for it.

  `patience` is how long it may take to open the connection, and `silence` how long nobody may answer for a picture. Both are in
  milliseconds. `clock` sends a message to the process that calls it, after such a time.
  """
  @type address :: %{
          url: String.t(),
          token: (-> {:ok, String.t()} | {:error, term()}),
          patience: pos_integer(),
          silence: pos_integer(),
          clock: (message :: term(), pos_integer() -> term())
        }

  @doc """
  Whether this is the made-up house, with which Orac runs while nothing is set. Each of its pages says so, so that nobody takes
  it for a real house. Nothing real moves there, so everybody can change its files.
  """
  @spec made_up?({module(), keyword()}) :: boolean()
  def made_up?(link \\ Application.fetch_env!(:orac, :home_assistant)),
    do: match?({StandIn, _options}, link)

  @doc """
  Asks the Home Assistant of this house, eg to put a device into another area. `type` and `fields` are those of its WebSocket
  API. Only what `Orac.HomeAssistant.Allowed` has goes out.
  """
  @spec ask(type :: String.t(), fields :: map()) :: answer()
  def ask(type, fields) do
    if Allowed.question?(type, fields) do
      {link, _options} = Application.fetch_env!(:orac, :home_assistant)
      link.ask(link, type, fields)
    else
      what = [type, fields[:domain], fields[:service]] |> Enum.reject(&is_nil/1) |> Enum.join(" ")
      names = Map.keys(fields)
      Logger.error("Orac does not ask Home Assistant for #{what} with #{inspect(names)}")
      {:error, :not_allowed}
    end
  end

  @doc """
  What each entity says now that these rooms need. One that Home Assistant does not have is not there. The link goes on to
  follow only the rooms of the house.
  """
  @spec states([Orac.House.Plan.t()]) :: {:ok, reports()} | {:error, trouble()}
  def states(plans) do
    {link, _options} = Application.fetch_env!(:orac, :home_assistant)
    link.states(link, plans)
  end

  @doc """
  Uses an intent of Home Assistant on a device, eg `HassStartTimer` on the phone that heard the person. The answer has the
  fields from which its own assistant makes a sentence. When Home Assistant cannot do it, the trouble is its code for that, eg
  `"failed_to_handle"`.

  Only what `Orac.HomeAssistant.Allowed` has goes out.
  """
  @spec intent(name :: String.t(), fields :: map(), device :: String.t() | nil) ::
          {:ok, map()} | {:error, trouble()}
  def intent(name, fields, device) do
    if Allowed.intent?(name, fields) do
      {link, options} = Application.fetch_env!(:orac, :home_assistant)
      link.intent(options, name, fields, device)
    else
      Logger.error("Orac does not use the intent #{name} with #{inspect(Map.keys(fields))}")
      {:error, :not_allowed}
    end
  end

  @doc "Whether `HassStartTimer` did not work because this device takes no timer (`intent/3`). With any other trouble, it can work later."
  @spec takes_no_timer?(trouble :: term()) :: boolean()
  def takes_no_timer?(trouble), do: trouble == "failed_to_handle"

  @doc """
  The words that a speech-to-text of Home Assistant finds in a sound, eg `"stt.faster_whisper"`. When there are none, the text
  is empty.

  The sound has 16,000 samples of 16 bits in each second, and one channel. `language` is one of those that this
  speech-to-text has, eg `"en"`.
  """
  @spec words(speech_to_text :: String.t(), language :: String.t(), sound :: binary()) ::
          {:ok, String.t()} | {:error, trouble()}
  def words("stt." <> _name = speech_to_text, language, sound) do
    {link, options} = Application.fetch_env!(:orac, :home_assistant)
    link.words(options, speech_to_text, language, sound)
  end

  @doc """
  From now on, this process gets `{:assistants, changes}` for each change of a voice assistant in Home Assistant. A change is
  `{how, assistant}`, with `"added"`, `"updated"` or `"removed"`, and with the voice assistant as Home Assistant gives it. With
  each `:up`, all of them come as `"added"`.

  The list is empty at each `:up`, and when Home Assistant has loaded or lost something that a voice assistant uses, eg a
  speech-to-text.
  """
  @spec follow_assistants() :: :ok | {:error, term()}
  def follow_assistants do
    {link, _options} = Application.fetch_env!(:orac, :home_assistant)
    Phoenix.PubSub.subscribe(Orac.PubSub, assistants_topic(link))
  end

  @doc "The topic on which the link with this name says that."
  @spec assistants_topic(link :: GenServer.name()) :: String.t()
  def assistants_topic(link), do: "assistants:#{inspect(link)}"

  @doc """
  Whether the person with this id is an administrator now, by the rule of Home Assistant itself: the owner, or an active
  person in its group of administrators.

  Nothing here remembers the answer. So a right that somebody has taken away is gone here too. Home Assistant gives the list
  of its people only to an administrator. So with another login of Orac, there is only its refusal.
  """
  @spec administrator(person_id :: String.t(), Registry.ask()) ::
          {:ok, boolean()} | {:error, trouble()}
  def administrator(id, ask \\ &ask/2) do
    with {:ok, people} <- ask.("config/auth/list", %{}),
         do: {:ok, Enum.any?(people, &(&1["id"] == id and administrator?(&1)))}
  end

  defp administrator?(%{"is_owner" => owner?, "is_active" => active?, "group_ids" => groups}),
    do: owner? or (active? and administrators() in groups)

  @doc "The id of its group of administrators. The Supervisor names the groups of a person by these ids too."
  @spec administrators() :: String.t()
  def administrators, do: "system-admin"

  @doc "Why there is no answer, as a sentence for a person."
  @spec why(trouble()) :: String.t()
  def why(:down), do: "Home Assistant does not answer."
  def why(:no_answer_in_time), do: "It did not answer in time."
  def why(:not_allowed), do: "Orac may not ask Home Assistant for that."

  # Orac asks everything with its own login, so this is never about the person at the page.
  def why("Unauthorized"),
    do: "Orac itself is not signed in as an administrator of Home Assistant."

  def why({:unexpected, words}), do: why(words)
  def why(words), do: "Home Assistant says: #{String.trim_trailing(words, ".")}."

  @doc """
  Starts the link.

  The options are `:owner`, the process to tell, and `:plans`, a function that gives the rooms as they are now.
  """
  @callback start_link(keyword()) :: GenServer.on_start()

  @doc "Says that the rooms have changed. The link then tells the state of each entity that is new."
  @callback follow(GenServer.server(), [Orac.House.Plan.t()]) :: :ok

  @doc "Sends an action to Home Assistant."
  @callback send_action(GenServer.server(), action()) :: :ok

  @doc "Asks Home Assistant something, as `ask/2` does."
  @callback ask(GenServer.server(), type :: String.t(), fields :: map()) :: answer()

  @doc """
  Where the picture of a camera (`Orac.Cameras`) can have a connection of its own. The made-up house has none, and with no link nobody
  knows whether Home Assistant answers.
  """
  @callback address(GenServer.server()) :: {:ok, address()} | :made_up | {:error, :down}

  @doc """
  Uses an intent, as `intent/3` does. It gets the options of the link and not its process, because Home Assistant takes an
  intent only over HTTP.
  """
  @callback intent(
              options :: keyword(),
              name :: String.t(),
              fields :: map(),
              device :: String.t() | nil
            ) :: {:ok, map()} | {:error, trouble()}

  @doc "Finds the words in a sound, as `words/3` does. Home Assistant takes a sound only over HTTP too."
  @callback words(
              options :: keyword(),
              speech_to_text :: String.t(),
              language :: String.t(),
              sound :: binary()
            ) :: {:ok, String.t()} | {:error, trouble()}

  @doc "Gives the states of what these rooms need, as `states/1` does."
  @callback states(GenServer.server(), [Orac.House.Plan.t()]) ::
              {:ok, reports()} | {:error, trouble()}
end
