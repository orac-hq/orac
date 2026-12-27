defmodule OracWeb.TestPhones do
  @moduledoc "A list of trusted phones for one test, and phones that read a code of this house (`Orac.TestPhone`)."

  import ExUnit.Callbacks, only: [start_supervised!: 1]

  alias Orac.{Phones, TestPhone}
  alias OracWeb.ThisHouse

  @administrator %{id: "anna", administrator?: true}

  @doc "Starts the list, with its file in this folder. `opts` are more options of `Orac.Phones.Server`. It gives the name."
  def start(test, folder, opts \\ []) do
    name = :"the phones of #{test}"

    start_supervised!(
      {Phones.Server, [name: name, file: Path.join(folder, "phones.json")] ++ opts}
    )

    name
  end

  @doc "Makes the house trust a phone with this name. It gives the id of the phone."
  def trusted(phones, name, phone \\ TestPhone.new()) do
    {:ok, %{phone: id, code: code}} = Phones.code(@administrator, name, phones)
    {:ok, ^id} = read(code, phones, phone)
    id
  end

  @doc "What a phone gets that has read this code."
  def read(code, phones, phone \\ TestPhone.new()),
    do: Phones.trust(ThisHouse.about().id, request(code, phone), phones)

  @doc "What it sends to the house then."
  def request(code, phone \\ TestPhone.new()),
    do: TestPhone.trust(phone, ThisHouse.about().id, code)
end
