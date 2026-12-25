defmodule Orac.HomeAssistant.CodesTest do
  use ExUnit.Case, async: true

  alias Orac.HomeAssistant.Codes

  # Each test has a Home Assistant of its own, because Orac counts for each address.
  setup %{test: test}, do: %{there: "http://#{test}"}

  test "failure: a begun sign-in brings one code, also when that one has brought a login", %{
    there: there
  } do
    assert Codes.bring(there, "one") == :ok
    assert Codes.bring(there, "one") == {:error, :brought_already}

    Codes.has_a_login(there, "one")
    assert Codes.bring(there, "one") == {:error, :brought_already}
  end

  test "failure: after two codes with no login, the next one waits until the first is too old", %{
    there: there
  } do
    assert Codes.bring(there, "one", 1_000) == :ok
    assert Codes.bring(there, "two", 1_300) == :ok
    assert Codes.bring(there, "three", 1_301) == {:error, :too_many_codes}
    assert Codes.bring("#{there}/another", "three", 1_301) == :ok

    first_too_old = 1_000 + Codes.lasts()
    assert Codes.bring(there, "three", first_too_old - 1) == {:error, :too_many_codes}
    assert Codes.bring(there, "three", first_too_old) == :ok
    assert Codes.bring(there, "four", first_too_old) == {:error, :too_many_codes}
  end

  test "success: a code that has brought a login keeps nobody waiting", %{there: there} do
    for secret <- ~w(one two three four) do
      assert Codes.bring(there, secret) == :ok
      Codes.has_a_login(there, secret)
    end
  end
end
