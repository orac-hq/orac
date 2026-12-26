defmodule Orac.Phones.Server do
  @moduledoc """
  The process that keeps the trusted phones, the codes for new ones, and the numbers of their orders (`Orac.Phones`).

  The phones are in a file. One is trusted only when it is in there, and it has lost its trust only when it is not in there any more. So a
  new start of Orac changes nothing.

  The codes and the numbers are only here. So a new start ends them, and nobody finds a code in a backup.

  The log says that a phone has come or gone, and never which one.
  """

  use GenServer

  require Logger

  alias Orac.Phones
  alias Orac.Phones.{Kept, Signed}
  alias Orac.PrivateFile

  # In seconds.
  @a_code 600
  @a_number 30

  # For one phone. Its id is no secret, so somebody at home can ask for numbers all day.
  @most_numbers 100

  @enforce_keys [:name, :file, :phones, :now, :uptime, :random]
  defstruct @enforce_keys ++ [codes: [], numbers: %{}]

  @doc """
  Starts the process.

  - `:file`: where the phones are.
  - `:name`: the name of this process, for a test that has one of its own.
  - `:now`, `:uptime` and `:random`: for a test. The first one says what time it is. The second one says for how long this computer has
    been on, in milliseconds. The last one gives a text that nobody can guess.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @doc "What `Orac.Phones.code/3` gives, for a name that is right."
  @spec code(GenServer.server(), name :: String.t()) ::
          %{phone: String.t(), code: String.t(), until: integer()}
  def code(server, name), do: Orac.call(server, {:code, name})

  @doc "What `Orac.Phones.trust/3` gives, for a request whose signature fits its words."
  @spec trust(GenServer.server(), %{
          words: String.t(),
          proof: term(),
          key: Signed.key(),
          was: String.t() | nil
        }) :: {:ok, id :: String.t()} | {:error, :code | :used | :not_kept}
  def trust(server, request), do: Orac.call(server, {:trust, request})

  @doc "The phones, with no key."
  @spec all(GenServer.server()) :: [Phones.phone()]
  def all(server), do: Orac.call(server, :all)

  @doc "Takes a phone off the list, or ends the code of one that has not come yet."
  @spec remove(GenServer.server(), id :: String.t()) :: :ok | {:error, :not_kept}
  def remove(server, id), do: Orac.call(server, {:remove, id})

  @doc "Keeps an order, and gives the number for it."
  @spec number(GenServer.server(), %{
          house: String.t(),
          phone: String.t() | nil,
          order: String.t(),
          name: String.t()
        }) :: {:ok, String.t()} | {:error, :phone}
  def number(server, order), do: Orac.call(server, {:number, order})

  @doc "What `Orac.Phones.accept/3` gives. `more` is what `Signed.more/1` gives. The other two can be anything."
  @spec accept(GenServer.server(), %{
          house: String.t(),
          number: term(),
          more: String.t(),
          signature: term()
        }) :: {:ok, order :: String.t(), phone :: String.t()} | {:error, :number | :signature}
  def accept(server, signed), do: Orac.call(server, {:accept, signed})

  @doc "How many numbers one phone can have. A further one ends the oldest."
  @spec most_numbers() :: pos_integer()
  def most_numbers, do: @most_numbers

  @doc "Where this process says that a phone has come or gone."
  @spec topic(GenServer.server()) :: String.t()
  def topic(server), do: "phones:#{inspect(server)}"

  @impl true
  def init(opts) do
    file = Keyword.fetch!(opts, :file)

    {:ok,
     %__MODULE__{
       name: Keyword.get(opts, :name, __MODULE__),
       file: file,
       phones:
         PrivateFile.read(file, &Kept.read/1, [], {"the trusted phones", "none is trusted"}),
       now: Keyword.get(opts, :now, &DateTime.utc_now/0),
       uptime: Keyword.get(opts, :uptime, fn -> System.monotonic_time(:millisecond) end),
       random: Keyword.get(opts, :random, &random/0)
     }}
  end

  # 128 random bits, as 22 letters.
  defp random, do: 16 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

  @impl true
  def handle_call(question, _from, state) do
    {answer, state} = state |> forget_what_is_over() |> answer(question)
    {:reply, answer, state}
  end

  defp forget_what_is_over(state) do
    {time, uptime} = clocks(state)
    open? = fn %{ends: {by_time, by_uptime}} -> by_time > time and by_uptime > uptime end
    numbers = Map.new(state.numbers, fn {id, all} -> {id, Enum.filter(all, open?)} end)
    %{state | codes: Enum.filter(state.codes, open?), numbers: numbers}
  end

  # In milliseconds. Somebody can set the first one, and the second one stands still while a computer sleeps. So the faster one ends a
  # code or a number.
  defp clocks(state), do: {DateTime.to_unix(state.now.(), :millisecond), state.uptime.()}

  defp in_seconds(state, seconds) do
    {time, uptime} = clocks(state)
    {time + 1_000 * seconds, uptime + 1_000 * seconds}
  end

  defp answer(state, :all),
    do: {for(phone <- state.phones, do: Map.take(phone, [:id, :name, :came])), state}

  defp answer(state, {:code, name}) do
    {until, _by_uptime} = ends = in_seconds(state, @a_code)
    # `key` is that of the phone that has used it.
    code = %{phone: state.random.(), code: state.random.(), name: name, ends: ends, key: nil}

    {%{phone: code.phone, code: code.code, until: div(until, 1_000)},
     %{state | codes: [code | state.codes]}}
  end

  defp answer(state, {:trust, %{words: words, proof: proof, key: key, was: was}}) do
    case Enum.find(state.codes, &Signed.proves?(words, proof, &1.code)) do
      nil -> {{:error, :code}, state}
      %{key: nil} = code -> let_in(state, code, key, was)
      # The first answer did not reach the phone.
      %{key: ^key, phone: id} -> {{:ok, id}, state}
      _another_phone_was_faster -> {{:error, :used}, state}
    end
  end

  defp answer(state, {:remove, id}) do
    left = without(state, [id])

    if left.phones == state.phones,
      do: {:ok, left},
      else: keep(state, left, :ok, "A phone is not trusted any more")
  end

  defp answer(state, {:number, %{phone: id} = order}) do
    if Enum.any?(state.phones, &(&1.id == id)) do
      number = state.random.()
      order = Map.merge(order, %{number: number, ends: in_seconds(state, @a_number)})
      all = Enum.take([order | numbers(state, id)], @most_numbers)
      {{:ok, number}, %{state | numbers: Map.put(state.numbers, id, all)}}
    else
      {{:error, :phone}, state}
    end
  end

  # A signature that does not fit ends nothing. Else somebody else at home could end each number of a phone.
  defp answer(state, {:accept, signed}) do
    with {phone, order} <- find(state, signed),
         words = Signed.order(order, signed.more),
         true <- Signed.fits?(words, signed.signature, phone.key) do
      newer = Enum.take_while(numbers(state, phone.id), &(&1 != order))
      {{:ok, order.order, phone.id}, %{state | numbers: Map.put(state.numbers, phone.id, newer)}}
    else
      nil -> {{:error, :number}, state}
      false -> {{:error, :signature}, state}
    end
  end

  defp find(state, %{house: house, number: number}) do
    Enum.find_value(state.phones, fn phone ->
      order = Enum.find(numbers(state, phone.id), &(&1.number == number and &1.house == house))
      if order, do: {phone, order}
    end)
  end

  # The newest one comes first.
  defp numbers(state, id), do: Map.get(state.numbers, id, [])

  # The code stays until its time is over, so that Orac can say what became of it. A key is on the list once. Else it would still have its
  # trust after an administrator has removed one of its entries.
  defp let_in(state, code, key, was) do
    came = DateTime.truncate(state.now.(), :second)
    phone = %{id: code.phone, name: code.name, key: key, came: came}
    codes = for one <- state.codes, do: if(one == code, do: %{code | key: key}, else: one)

    # Only the phone says which one it was, and an administrator gives the names. So that counts for an entry with the same name.
    before =
      for one <- state.phones,
          one.key == key or (one.id == was and one.name == code.name),
          do: one.id

    left = without(%{state | codes: codes}, before)
    new = %{left | phones: left.phones ++ [phone]}
    keep(state, new, {:ok, phone.id}, "A phone is trusted now")
  end

  # With its trust, a phone loses its code and its numbers too.
  defp without(state, ids) do
    %{
      state
      | phones: Enum.reject(state.phones, &(&1.id in ids)),
        codes: Enum.reject(state.codes, &(&1.phone in ids)),
        numbers: Map.drop(state.numbers, ids)
    }
  end

  # Nothing changes before it is on the disk.
  defp keep(state, new, answer, line) do
    PrivateFile.write!(new.file, Kept.text(new.phones))
    Logger.info(line)
    :ok = Phoenix.PubSub.broadcast(Orac.PubSub, topic(new.name), :phones_changed)
    {answer, new}
  rescue
    error in [File.Error, File.RenameError] ->
      Logger.error("Orac cannot write the trusted phones down. #{Exception.message(error)}")
      {{:error, :not_kept}, state}
  end
end
