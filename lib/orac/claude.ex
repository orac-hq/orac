defmodule Orac.Claude do
  @moduledoc """
  Claude, as a chat sees it.

  A link asks Claude one time and waits for the whole answer. Meanwhile it tells each piece of text as soon as it
  comes. A link knows nothing of the house, and it presses nothing. When Claude wants to use a button, the answer
  has a call of a tool in it, and `Orac.Chat.Server` decides what becomes of that. Calls have no text, and an answer with
  many of them takes some seconds. So for each piece of a call, a link tells an empty piece.

  `config :orac, :claude` says which link the app uses, as `{module, opts}`:

  - `Orac.Claude.Api` asks the real Claude;
  - `Orac.Claude.StandIn` knows a few sentences. It needs no key, no money and no internet.

  A chat of the voice adds `:model` to these options, because it has a Claude of its own (`Orac.Claude.Model`). A search of the
  web does so too (`Orac.Chat.Search`).
  """

  @typedoc """
  What Claude gets: what it has to know, the tools that it can call, and the conversation so far. `messages` are as
  the Claude API wants them. The last one is of the person.

  With `once?`, no later request begins with the same words. So it is not worth the money to keep them for that.
  """
  @type request :: %{
          required(:system) => String.t(),
          required(:tools) => [map()],
          required(:messages) => [map()],
          optional(:once?) => boolean()
        }

  @typedoc """
  What Claude said. `content` has the blocks of the answer, as they came. They go back with the next message
  (`Orac.Chat.Turn`), and nobody changes what Claude thought, because the API checks that. `stop_reason` says why the answer
  ended, eg `"tool_use"` when Claude waits for the results of its calls. The smaller Claude can also have calls with another
  reason.
  """
  @type answer :: %{content: [map()], stop_reason: String.t()}

  @typedoc """
  Why no answer came:

  - `:no_key`: the app has no key for Claude, or Claude does not accept it;
  - `:no_money`: the account of that key has no money left, or it is at its limit;
  - `:limit`: Claude has cost as much today as the settings of Orac allow (`Orac.Claude.Limit`);
  - `:no_internet`: the app cannot reach Claude, or no answer came in time;
  - `:too_much`: the answer or the request got too long, or Claude needed too many answers for one message;
  - `:busy`: a moment later, it can work. The answers that are on their way can cost the rest of that limit, or Home Assistant does
    not give Orac its settings;
  - `:other`: something else. The log of the app says what.
  """
  @type trouble :: :no_key | :no_money | :limit | :no_internet | :too_much | :busy | :other

  @doc """
  Asks Claude, and gives the whole answer. `tell` gets each piece of its text meanwhile, in order. An empty piece says that
  something else of the answer came.
  """
  @callback answer(request(), tell :: (String.t() -> term()), opts :: keyword()) ::
              {:ok, answer()} | {:error, trouble()}

  @doc """
  Whether there is a Claude to ask. For the real one, that is whether the app has a key. Nobody asks Claude whether the key is
  a good one.
  """
  @callback there?(opts :: keyword()) :: boolean()
end
