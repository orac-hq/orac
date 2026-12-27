defmodule Orac.SecretFreeFormatterTest do
  # While another test captures the log, the handler of the app is not there. So this one runs alone.
  use ExUnit.Case, async: false

  alias Orac.SecretFreeFormatter

  test "invariant: no key and no token gets through, and the rest of the line stays" do
    assert write("x-api-key: sk-ant-made-up_1, then eyJmade.up-2.token_3.") ==
             "x-api-key: <key>, then <token>."
  end

  # 112 digits have the token of the Supervisor, and 128 have a login at Home Assistant.
  for bytes <- [56, 64] do
    test "invariant: a secret of #{2 * bytes} digits does not get through" do
      secret = unquote(bytes) |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower)
      assert write("Bearer #{secret} to 0123456789abcdef") == "Bearer <token> to 0123456789abcdef"
    end
  end

  test "invariant: a secret in the report of a crash is hidden" do
    headers = [{"x-api-key", "sk-ant-made-up"}, {~c"x-api-key", ~c"sk-ant-made-up"}]

    line = write(Exception.format(:error, %MatchError{term: headers}))

    assert line =~ "x-api-key"
    refute line =~ "made-up"
  end

  test "invariant: a line ends at the first byte that is no text, and no key before that gets through" do
    assert write("x-api-key: sk-ant-made-up" <> <<255>> <> ", then sk-ant-made-up_1") ==
             "x-api-key: <key> (the rest is not text)\n"
  end

  test "success: a line with no secret stays as it is" do
    assert write("Louder in the Küche, 21 °C") == "Louder in the Küche, 21 °C"
  end

  test "invariant: the log of the app has this formatter once" do
    {:ok, %{formatter: {SecretFreeFormatter, {inner, _config}} = formatter}} =
      :logger.get_handler_config(:default)

    assert inner == Logger.Formatter
    assert SecretFreeFormatter.around(formatter) == formatter
  end

  defp write(text) do
    {module, config} = SecretFreeFormatter.around(Logger.Formatter.new(format: "$message"))
    event = %{level: :info, msg: {:string, text}, meta: %{time: System.system_time(:microsecond)}}
    module.format(event, config)
  end
end
