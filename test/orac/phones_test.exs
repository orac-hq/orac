defmodule Orac.PhonesTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Orac.HouseCase, only: [log_from: 2]

  alias Orac.Phones
  alias Orac.Phones.Server
  alias Orac.{TestClock, TestFolder, TestPhone, TestPuck}

  @moduletag :tmp_dir

  @evening ~U[2026-02-03 20:00:00Z]
  @administrator %{id: "anna", administrator?: true}
  @somebody %{id: "ben", administrator?: false}
  @house "this-house"
  @look "look home/hall/camera"
  @unlock "unlock home/hall/front-door"

  # In milliseconds.
  @a_code 10 * 60_000
  @a_number 30_000

  setup %{test: test, tmp_dir: folder} do
    # Somebody can set the clock. How long the computer has been on goes its own way.
    now = TestClock.now(:clock, @evening)
    uptime = TestClock.now(:uptime, @evening)

    context = %{
      server: test,
      options: [
        name: test,
        file: Path.join(folder, "phones.json"),
        now: now,
        uptime: fn -> DateTime.to_unix(uptime.(), :millisecond) end
      ]
    }

    start_supervised!({Server, context.options})
    context
  end

  # A page asks with no name of a process.
  test "success: it runs with Orac, and at first it trusts nobody" do
    assert Phones.all() == []
  end

  describe "a code" do
    test "success: the phone that uses it has the name and the id that the administrator knows",
         context do
      assert {:ok, %{phone: id, code: code, until: until}} =
               Phones.code(@administrator, " Anna's iPhone ", context.server)

      assert until == DateTime.to_unix(@evening) + div(@a_code, 1_000)
      assert Phones.all(context.server) == []

      assert trust(context, TestPhone.new(), code) == {:ok, id}
      assert Phones.all(context.server) == [%{id: id, name: "Anna's iPhone", came: @evening}]
    end

    test "failure: only an administrator gets one", context do
      assert Phones.code(@somebody, "Ben's iPhone", context.server) == {:error, :not_allowed}
    end

    test "failure: the name has 1 to 50 letters on one line", context do
      assert {:ok, _code} =
               Phones.code(@administrator, String.duplicate("é", 50), context.server)

      for name <- ["", "  ", String.duplicate("a", 51), "Anna's\niPhone", "Anna\u2028's", "\e[1m"] do
        answer = Phones.code(@administrator, name, context.server)
        assert {name, answer} == {name, {:error, :name}}
      end
    end

    test "invariant: each one has 128 bits of its own", context do
      codes = for _again <- 1..3, do: code(context).code
      assert Enum.uniq(codes) == codes

      for code <- codes,
          do: assert({:ok, <<_random::128>>} = Base.url_decode64(code, padding: false))
    end
  end

  describe "the trust" do
    test "success: who waits for a phone hears that it has come", context do
      :ok = Phones.subscribe(context.server)
      %{code: code} = code(context)
      refute_received :phones_changed
      {:ok, _id} = trust(context, TestPhone.new(), code)
      assert_received :phones_changed
    end

    test "success: two codes can be open at the same time, each for its own phone", context do
      [first, second] = for name <- ["Anna's iPhone", "Ben's iPhone"], do: code(context, name)
      assert trust(context, TestPhone.new(), second.code) == {:ok, second.phone}
      assert trust(context, TestPhone.new(), first.code) == {:ok, first.phone}

      names = for phone <- Phones.all(context.server), do: phone.name
      assert names == ["Ben's iPhone", "Anna's iPhone"]
    end

    # The first answer can get lost on its way.
    test "success: the same phone gets the same answer once more", context do
      phone = TestPhone.new()
      %{phone: id, code: code} = code(context)
      assert trust(context, phone, code) == {:ok, id}
      assert trust(context, phone, code) == {:ok, id}
      assert [%{id: ^id}] = Phones.all(context.server)
    end

    test "failure: another phone hears that somebody has used the code", context do
      %{phone: id, code: code} = code(context)
      assert trust(context, TestPhone.new(), code) == {:ok, id}
      assert trust(context, TestPhone.new(), code) == {:error, :used}
      assert [%{id: ^id}] = Phones.all(context.server)
    end

    test "invariant: of two phones at the same moment, the house trusts one", context do
      %{phone: id, code: code} = code(context)

      answers =
        for _phone <- 1..2 do
          request = TestPhone.trust(TestPhone.new(), @house, code)
          Task.async(fn -> Phones.trust(@house, request, context.server) end)
        end

      assert answers |> Task.await_many() |> Enum.sort() == [{:error, :used}, {:ok, id}]
      assert [%{id: ^id}] = Phones.all(context.server)
    end

    test "failure: a code ends after ten minutes", context do
      [first, second] = for _code <- 1..2, do: code(context)
      pass(@a_code - 1)
      assert trust(context, TestPhone.new(), first.code) == {:ok, first.phone}
      pass(1)
      assert trust(context, TestPhone.new(), second.code) == {:error, :code}
      # Nobody knows any more that somebody has used this one.
      assert trust(context, TestPhone.new(), first.code) == {:error, :code}
    end

    # Somebody can set the first clock, and the second one stands still while the computer sleeps.
    test "invariant: the faster one of the two clocks ends it", context do
      for clock <- [:clock, :uptime] do
        %{code: code} = code(context)
        TestClock.sleep(clock, @a_code)
        assert {clock, trust(context, TestPhone.new(), code)} == {clock, {:error, :code}}
      end
    end

    test "failure: with another code, nothing happens", context do
      %{code: code} = code(context)
      assert trust(context, TestPhone.new(), "another-code") == {:error, :code}
      assert trust(context, TestPhone.new(), code <> "1") == {:error, :code}
      assert Phones.all(context.server) == []
    end

    # The one who changes it does not know the code.
    test "failure: a request that somebody has changed on its way does nothing", context do
      %{code: code} = code(context)
      request = TestPhone.trust(TestPhone.new(), @house, code)
      %{"key" => key, "signature" => signature} = TestPhone.trust(TestPhone.new(), @house, "none")

      for wrong <- [
            %{request | "key" => key},
            %{request | "key" => key, "signature" => signature},
            %{request | "signature" => signature},
            %{request | "proof" => Base.encode64(<<0::256>>)},
            Map.put(request, "was", "another-id"),
            Map.put(request, "was", 7),
            Map.delete(request, "key"),
            Map.delete(request, "proof"),
            Map.delete(request, "signature"),
            %{request | "key" => Base.encode64(<<4, 1::512>>)},
            %{}
          ],
          do: assert(Phones.trust(@house, wrong, context.server) == {:error, :code})

      assert Phones.all(context.server) == []
      # None of them has used up the code.
      assert {:ok, _id} = Phones.trust(@house, request, context.server)
    end

    test "failure: a request for another house does nothing in this one", context do
      %{code: code} = code(context)
      request = TestPhone.trust(TestPhone.new(), "another-house", code)
      assert Phones.trust(@house, request, context.server) == {:error, :code}
    end

    test "success: a phone that comes back takes the place of its entry of before", context do
      {first, id} = trusted(context, "Anna's iPhone")
      {_ben, other} = trusted(context, "Ben's iPhone")
      number = number(context, id)

      %{phone: new, code: code} = code(context, "Anna's iPhone")
      request = TestPhone.trust(TestPhone.new(), @house, code, id)
      assert Phones.trust(@house, request, context.server) == {:ok, new}

      assert [%{id: ^other}, %{id: ^new, name: "Anna's iPhone"}] = Phones.all(context.server)
      assert Phones.accept(@house, answer(first, number), context.server) == {:error, :number}
    end

    # Only the phone itself says which one it was.
    test "failure: it does not take the place of a phone with another name", context do
      {anna, id} = trusted(context, "Anna's iPhone")
      %{phone: new, code: code} = code(context, "Ben's iPhone")
      request = TestPhone.trust(TestPhone.new(), @house, code, id)
      assert Phones.trust(@house, request, context.server) == {:ok, new}

      assert [%{id: ^id}, %{id: ^new}] = Phones.all(context.server)
      assert {:ok, _order, ^id} = accept(context, anna, id)
    end

    test "failure: it does not end the code of a phone that has not come yet", context do
      [first, second] = for _code <- 1..2, do: code(context)
      request = TestPhone.trust(TestPhone.new(), @house, second.code, first.phone)
      assert Phones.trust(@house, request, context.server) == {:ok, second.phone}
      assert trust(context, TestPhone.new(), first.code) == {:ok, first.phone}
    end

    # Else it would still have its trust after a `remove`.
    test "invariant: one key is on the list once", context do
      {phone, _id} = trusted(context, "Anna's old name")
      %{phone: id, code: code} = code(context)
      assert trust(context, phone, code) == {:ok, id}
      assert [%{id: ^id, name: "Anna's iPhone"}] = Phones.all(context.server)
    end

    test "success: an entry of before that is gone does not stop it", context do
      %{phone: id, code: code} = code(context)
      request = TestPhone.trust(TestPhone.new(), @house, code, "a-removed-id")
      assert Phones.trust(@house, request, context.server) == {:ok, id}
    end
  end

  describe "an order" do
    setup context do
      {phone, id} = trusted(context)
      %{phone: phone, id: id}
    end

    test "success: Orac takes the one that belongs to the number, and says whose it is",
         %{phone: phone} = context do
      number = number(context, context.id, @unlock, "Front Door")
      signed = answer(phone, number, @unlock, "Front Door")
      assert Phones.accept(@house, signed, context.server) == {:ok, @unlock, context.id}
    end

    test "success: a text that it brings is signed too", %{phone: phone} = context do
      number = number(context, context.id)
      signed = answer(phone, number, @look, "Hall", "an offer")

      for other <- [%{signed | "with" => "another offer"}, Map.delete(signed, "with")],
          do: assert(Phones.accept(@house, other, context.server) == {:error, :signature})

      assert Phones.accept(@house, signed, context.server) == {:ok, @look, context.id}
    end

    test "failure: a number works once", %{phone: phone} = context do
      signed = answer(phone, number(context, context.id))
      assert Phones.accept(@house, signed, context.server) == {:ok, @look, context.id}
      assert Phones.accept(@house, signed, context.server) == {:error, :number}
    end

    test "failure: a number works for 30 seconds", %{phone: phone} = context do
      [first, second] = for _number <- 1..2, do: answer(phone, number(context, context.id))
      pass(@a_number - 1)
      assert Phones.accept(@house, first, context.server) == {:ok, @look, context.id}
      pass(1)
      assert Phones.accept(@house, second, context.server) == {:error, :number}
    end

    # Else a clock that somebody sets back gives an old signature some more time.
    test "invariant: it is the same when somebody sets the clock", %{phone: phone} = context do
      signed = answer(phone, number(context, context.id))
      TestClock.sleep(:clock, -60 * @a_number)
      TestClock.sleep(:uptime, @a_number)
      assert Phones.accept(@house, signed, context.server) == {:error, :number}
    end

    # Its other clock stands still then.
    test "invariant: it is the same when the computer sleeps", %{phone: phone} = context do
      signed = answer(phone, number(context, context.id))
      TestClock.sleep(:clock, @a_number)
      assert Phones.accept(@house, signed, context.server) == {:error, :number}
    end

    test "invariant: it ends the older numbers of that phone, and no other ones",
         %{phone: phone} = context do
      {ben, bens_id} = trusted(context, "Ben's iPhone")
      of_ben = answer(ben, number(context, bens_id))
      [old, middle, new] = for _number <- 1..3, do: answer(phone, number(context, context.id))

      assert Phones.accept(@house, middle, context.server) == {:ok, @look, context.id}
      assert Phones.accept(@house, old, context.server) == {:error, :number}
      assert Phones.accept(@house, new, context.server) == {:ok, @look, context.id}
      assert Phones.accept(@house, of_ben, context.server) == {:ok, @look, bens_id}
    end

    test "failure: a signature for something else does not fit, and uses up nothing",
         %{phone: phone} = context do
      number = number(context, context.id)
      signed = answer(phone, number)

      for wrong <- [
            answer(phone, number, @unlock, "Hall"),
            answer(phone, number, @look, "Garage Door"),
            answer(TestPhone.new(), number),
            %{answer(phone, "another-number") | "number" => number},
            Map.delete(signed, "signature"),
            Map.put(signed, "with", 7)
          ],
          do: assert(Phones.accept(@house, wrong, context.server) == {:error, :signature})

      assert Phones.accept(@house, signed, context.server) == {:ok, @look, context.id}
    end

    test "failure: one for another house does nothing in this one", %{phone: phone} = context do
      number = number(context, context.id)
      there = %{house: "another-house", number: number, order: @look, name: "Hall"}
      signed = TestPhone.answer(phone, there)
      assert Phones.accept(@house, signed, context.server) == {:error, :signature}
      assert Phones.accept("another-house", signed, context.server) == {:error, :number}
    end

    test "failure: with no number, or with one that nobody has, there is no order", context do
      for request <- [%{}, %{"number" => 7}, %{"number" => "none", "signature" => "none"}],
          do: assert(Phones.accept(@house, request, context.server) == {:error, :number})
    end

    test "failure: only a phone on the list gets a number", context do
      for id <- [nil, "none", code(context).phone] do
        answer = Phones.number(@house, id, @look, "Hall", context.server)
        assert {id, answer} == {id, {:error, :phone}}
      end
    end

    # Everybody at home can ask for them.
    test "invariant: too many numbers end only the oldest ones of that phone",
         %{phone: phone} = context do
      {ben, bens_id} = trusted(context, "Ben's iPhone")
      of_ben = answer(ben, number(context, bens_id))
      first = answer(phone, number(context, context.id))
      second = answer(phone, number(context, context.id))
      for _number <- 2..Server.most_numbers()//1, do: number(context, context.id)

      assert Phones.accept(@house, first, context.server) == {:error, :number}
      assert Phones.accept(@house, second, context.server) == {:ok, @look, context.id}
      assert Phones.accept(@house, of_ben, context.server) == {:ok, @look, bens_id}
    end
  end

  describe "when an administrator removes a phone" do
    test "success: its next order does nothing, also one that has its number already", context do
      {phone, id} = trusted(context)
      {_ben, other} = trusted(context, "Ben's iPhone")
      signed = answer(phone, number(context, id))
      :ok = Phones.subscribe(context.server)

      assert Phones.remove(@administrator, id, context.server) == :ok
      assert_received :phones_changed
      assert [%{id: ^other}] = Phones.all(context.server)

      assert Phones.accept(@house, signed, context.server) == {:error, :number}
      assert Phones.number(@house, id, @look, "Hall", context.server) == {:error, :phone}
    end

    # Its code is still open for some minutes. Else the phone would be back with it.
    test "success: the phone does not come back with the same request", context do
      phone = TestPhone.new()
      %{phone: id, code: code} = code(context)
      assert trust(context, phone, code) == {:ok, id}
      assert Phones.remove(@administrator, id, context.server) == :ok
      assert trust(context, phone, code) == {:error, :code}
      assert Phones.all(context.server) == []
    end

    test "success: the code of a phone that has not come yet ends", context do
      %{phone: id, code: code} = code(context)
      other = code(context)
      :ok = Phones.subscribe(context.server)
      assert Phones.remove(@administrator, id, context.server) == :ok
      refute_received :phones_changed
      assert trust(context, TestPhone.new(), code) == {:error, :code}
      assert trust(context, TestPhone.new(), other.code) == {:ok, other.phone}
    end

    test "success: one that is gone already is no trouble", context do
      assert Phones.remove(@administrator, "none", context.server) == :ok
    end

    test "failure: nobody else can do it", context do
      {_phone, id} = trusted(context)
      assert Phones.remove(@somebody, id, context.server) == {:error, :not_allowed}
      assert [%{id: ^id}] = Phones.all(context.server)
    end
  end

  describe "the file" do
    test "success: after a new start, the phones are there, and the codes and the numbers are over",
         context do
      {phone, id} = trusted(context)
      phones = Phones.all(context.server)
      %{code: code} = code(context)
      signed = answer(phone, number(context, id))

      start_again(context)
      assert Phones.all(context.server) == phones
      assert Phones.accept(@house, signed, context.server) == {:error, :number}
      assert trust(context, TestPhone.new(), code) == {:error, :code}

      again = answer(phone, number(context, id))
      assert Phones.accept(@house, again, context.server) == {:ok, @look, id}
    end

    test "invariant: there is none before the first trust, and no code is ever in it", context do
      %{code: code} = code(context)
      refute File.exists?(context.options[:file])
      {:ok, _id} = trust(context, TestPhone.new(), code)
      refute File.read!(context.options[:file]) =~ code
    end

    test "failure: when the disk takes nothing, nothing has changed", context do
      {phone, id} = trusted(context)
      %{phone: new, code: code} = code(context)
      signed = answer(phone, number(context, id))
      :ok = Phones.subscribe(context.server)
      TestFolder.read_only(context.tmp_dir)

      log =
        capture_log(fn ->
          assert trust(context, TestPhone.new(), code) == {:error, :not_kept}
          assert Phones.remove(@administrator, id, context.server) == {:error, :not_kept}
        end)

      assert log =~ "Orac cannot write the trusted phones down. "
      refute_received :phones_changed
      assert [%{id: ^id}] = Phones.all(context.server)
      assert Phones.accept(@house, signed, context.server) == {:ok, @look, id}

      # The code is still open.
      File.chmod!(context.tmp_dir, 0o700)
      assert trust(context, TestPhone.new(), code) == {:ok, new}
    end

    test "failure: with one that Orac cannot read, it trusts nobody, and the text is not lost",
         context do
      {_phone, id} = trusted(context)
      file = context.options[:file]
      text = File.read!(file)
      File.write!(file, binary_part(text, 0, byte_size(text) - 1))
      log = capture_log(fn -> start_again(context) end)

      assert log =~
               "Orac cannot read the trusted phones, so none is trusted. #{file}: Orac did not write this text. " <>
                 "The file is now #{file}.old"

      assert Phones.all(context.server) == []
      assert Phones.number(@house, id, @look, "Hall", context.server) == {:error, :phone}
      trusted(context)
      assert File.read!(file <> ".old") =~ id
    end

    test "failure: one phone that Orac cannot read does not take the others with it", context do
      trusted(context)
      {_phone, id} = trusted(context, "Ben's iPhone")
      file = context.options[:file]
      %{"phones" => [anna, ben]} = file |> File.read!() |> Jason.decode!()

      wrong = [%{anna | "key" => "no key"}, %{anna | "came" => "today"}, 7]
      File.write!(file, Jason.encode!(%{phones: wrong ++ [ben]}))
      log = capture_log(fn -> start_again(context) end)

      assert log =~ "Orac cannot read #{length(wrong)} of the trusted phones. #{file}: The whole"
      assert [%{id: ^id, name: "Ben's iPhone"}] = Phones.all(context.server)
    end
  end

  test "invariant: the log says that a phone has come or gone, and not which one", context do
    log_from(Server, :info)

    log =
      TestPuck.log_of([Process.whereis(context.server)], fn ->
        {phone, id} = trusted(context)
        {:ok, _order, ^id} = accept(context, phone, id)
        {:error, :signature} = accept(context, TestPhone.new(), id)
        :ok = Phones.remove(@administrator, id, context.server)
      end)

    assert log =~
             ~r/\A\S+ A phone is trusted now\n\S+ A phone is not trusted any more\z/
  end

  # The codes, the ids and the numbers are those of the examples.
  test "success: what Apple's own code has signed goes all the way", context do
    %{"trusts" => [first, second], "orders" => orders} = TestPhone.by_apple()
    [one, two] = orders
    texts = [second["was"], first["code"], "new-id", second["code"], one["number"], two["number"]]
    texts = start_supervised!({Agent, fn -> texts end}, id: :texts)
    random = fn -> Agent.get_and_update(texts, &{hd(&1), tl(&1)}) end
    start_again(%{context | options: Keyword.put(context.options, :random, random)})
    house = first["house"]

    code(context)
    assert Phones.trust(house, first, context.server) == {:ok, second["was"]}
    code(context)
    assert Phones.trust(house, second, context.server) == {:ok, "new-id"}
    assert [%{id: "new-id"}] = Phones.all(context.server)

    for %{"order" => order, "name" => name, "number" => number} = signed <- orders do
      assert Phones.number(house, "new-id", order, name, context.server) == {:ok, number}
      assert Phones.accept(house, signed, context.server) == {:ok, order, "new-id"}
    end
  end

  defp start_again(context) do
    stop_supervised!(Server)
    start_supervised!({Server, context.options})
  end

  defp pass(time), do: for(clock <- [:clock, :uptime], do: TestClock.sleep(clock, time))

  defp code(context, name \\ "Anna's iPhone") do
    {:ok, code} = Phones.code(@administrator, name, context.server)
    code
  end

  defp trust(context, phone, code),
    do: Phones.trust(@house, TestPhone.trust(phone, @house, code), context.server)

  # A phone that the house trusts, and its id.
  defp trusted(context, name \\ "Anna's iPhone") do
    phone = TestPhone.new()
    %{phone: id, code: code} = code(context, name)
    {:ok, ^id} = trust(context, phone, code)
    {phone, id}
  end

  defp number(context, id, order \\ @look, name \\ "Hall") do
    {:ok, number} = Phones.number(@house, id, order, name, context.server)
    number
  end

  defp answer(phone, number, order \\ @look, name \\ "Hall", more \\ nil) do
    order = %{house: @house, number: number, order: order, name: name}
    TestPhone.answer(phone, order, more)
  end

  defp accept(context, phone, id),
    do: Phones.accept(@house, answer(phone, number(context, id)), context.server)
end
