defmodule Orac.JsonRequestTest do
  use ExUnit.Case, async: true

  alias Orac.{JsonRequest, OneAnswer}

  # A request can carry Orac's login at Home Assistant, or the sound of a home. Erlang's client goes to the other address by
  # itself when nobody forbids it, and it takes all of that along.
  test "invariant: a request goes to its own address alone, also when the server there names another one" do
    secret = [{"authorization", "Bearer a-token"}]

    ways = [
      &JsonRequest.get(&1, secret),
      &JsonRequest.post(&1, {:form, %{token: "a-login"}}, secret),
      &JsonRequest.post_bytes(&1, "a sound", secret, 30_000)
    ]

    for status <- [301, 302, 303, 307, 308], ask <- ways do
      elsewhere = OneAnswer.start(200, "{}") <> "/elsewhere"
      there = OneAnswer.start(status, "", :port, [{"location", elsewhere}]) <> "/auth/token"
      assert ask.(there) == {:ok, {status, nil}}
      assert_received {:request, %{request_path: "/auth/token"}, _body}
      refute_received {:request, _asked, _body}
    end
  end
end
