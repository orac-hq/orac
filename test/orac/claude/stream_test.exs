defmodule Orac.Claude.StreamTest do
  use ExUnit.Case, async: true

  alias Orac.Claude.Stream

  # An answer as the API sends it: some thinking, a text, and two calls. The second one has no input.
  @events [
    %{
      type: "message_start",
      message: %{
        id: "msg_1",
        role: "assistant",
        content: [],
        usage: %{input_tokens: 25, output_tokens: 1}
      }
    },
    %{
      type: "content_block_start",
      index: 0,
      content_block: %{type: "thinking", thinking: "", signature: ""}
    },
    %{type: "content_block_delta", index: 0, delta: %{type: "thinking_delta", thinking: "Loud"}},
    %{type: "content_block_delta", index: 0, delta: %{type: "thinking_delta", thinking: "er."}},
    %{
      type: "content_block_delta",
      index: 0,
      delta: %{type: "signature_delta", signature: "EqQBCg=="}
    },
    %{type: "content_block_stop", index: 0},
    %{type: "ping"},
    %{type: "content_block_start", index: 1, content_block: %{type: "text", text: ""}},
    %{type: "content_block_delta", index: 1, delta: %{type: "text_delta", text: "Ich mache "}},
    %{
      type: "content_block_delta",
      index: 1,
      delta: %{type: "text_delta", text: "lauter, für dich."}
    },
    %{type: "content_block_stop", index: 1},
    %{
      type: "content_block_start",
      index: 2,
      content_block: %{type: "tool_use", id: "toolu_1", name: "press_keys", input: %{}}
    },
    %{
      type: "content_block_delta",
      index: 2,
      delta: %{type: "input_json_delta", partial_json: ""}
    },
    %{
      type: "content_block_delta",
      index: 2,
      delta: %{type: "input_json_delta", partial_json: ~s({"room": "home/the-d)}
    },
    %{
      type: "content_block_delta",
      index: 2,
      delta: %{type: "input_json_delta", partial_json: ~s(en", "keys": ["volume_up"]})}
    },
    %{type: "content_block_stop", index: 2},
    %{
      type: "content_block_start",
      index: 3,
      content_block: %{type: "tool_use", id: "toolu_2", name: "look", input: %{}}
    },
    %{type: "content_block_stop", index: 3},
    %{
      type: "message_delta",
      delta: %{stop_reason: "tool_use", stop_sequence: nil},
      usage: %{output_tokens: 89}
    },
    %{type: "message_stop"}
  ]

  @pieces ["Ich mache ", "lauter, für dich."]

  @content [
    %{"type" => "thinking", "thinking" => "Louder.", "signature" => "EqQBCg=="},
    %{"type" => "text", "text" => "Ich mache lauter, für dich."},
    %{
      "type" => "tool_use",
      "id" => "toolu_1",
      "name" => "press_keys",
      "input" => %{"room" => "home/the-den", "keys" => ["volume_up"]}
    },
    %{"type" => "tool_use", "id" => "toolu_2", "name" => "look", "input" => %{}}
  ]

  test "success: the blocks of the answer are whole, and each piece of its text comes in order" do
    {pieces, stream} = read([bytes(@events)])
    assert pieces == @pieces
    assert Stream.result(stream) == {:ok, %{content: @content, stop_reason: "tool_use"}}
  end

  test "invariant: so they are wherever the bytes end, also in the middle of a letter" do
    bytes = bytes(@events)

    for size <- 1..(byte_size(bytes) - 1) do
      <<first::binary-size(^size), rest::binary>> = bytes
      {pieces, stream} = read([first, rest])
      assert {size, pieces} == {size, @pieces}
      assert Stream.result(stream) == {:ok, %{content: @content, stop_reason: "tool_use"}}
    end
  end

  test "success: lines can end as on Windows, and an event can have a comment" do
    bytes = @events |> bytes() |> String.replace("\n", "\r\n")
    {pieces, stream} = read([": hello\r\n\r\n" <> bytes])
    assert pieces == @pieces
    assert {:ok, %{content: @content}} = Stream.result(stream)
  end

  # An answer that calls many buttons has no text. So this is all that shows that it still comes.
  test "success: a part that is no text is an empty piece, and a sign of life is none" do
    for {event, piece} <- [
          {Enum.find(@events, &(&1[:content_block][:type] == "tool_use")), ""},
          {Enum.find(@events, &(&1[:delta][:type] == "input_json_delta")), ""},
          {Enum.find(@events, &(&1[:delta][:type] == "text_delta")), hd(@pieces)}
        ] do
      assert {[^piece], _stream} = Stream.add(started(), bytes([event]))
    end

    assert {[], _stream} = Stream.add(started(), bytes([%{type: "ping"}]))
  end

  test "invariant: there is no result before the last event" do
    {_pieces, stream} = read([bytes(Enum.drop(@events, -1))])
    assert Stream.result(stream) == nil
  end

  test "success: events, blocks and pieces that the API does not have yet change nothing" do
    new = [
      %{type: "message_note", note: "new"},
      %{type: "content_block_delta", index: 1, delta: %{type: "colour_delta", colour: "red"}}
    ]

    {_pieces, stream} = read([bytes(List.insert_at(@events, 9, new) |> List.flatten())])
    assert {:ok, %{content: @content}} = Stream.result(stream)

    block = %{type: "picture", source: "a cat"}
    start = %{type: "content_block_start", index: 4, content_block: block}
    {_pieces, stream} = read([bytes(List.insert_at(@events, 18, start))])
    content = @content ++ [%{"type" => "picture", "source" => "a cat"}]
    assert {:ok, %{content: ^content}} = Stream.result(stream)
  end

  # The smaller Claude does that now and then. The API says `tool_use` for most calls.
  test "success: a whole call counts too when Claude ends its turn with it" do
    end_turn = %{
      type: "message_delta",
      delta: %{stop_reason: "end_turn"},
      usage: %{output_tokens: 89}
    }

    {_pieces, stream} = read([bytes(Enum.drop(@events, -2) ++ [end_turn, List.last(@events)])])
    assert Stream.result(stream) == {:ok, %{content: @content, stop_reason: "end_turn"}}
  end

  # It ends in the middle of the input of the first call.
  test "failure: an answer that got too long gives what there is, and reads no call" do
    cut_off = [
      %{
        type: "message_delta",
        delta: %{stop_reason: "max_tokens"},
        usage: %{output_tokens: 4_000}
      },
      %{type: "message_stop"}
    ]

    {pieces, stream} = read([bytes(Enum.take(@events, 14) ++ cut_off)])
    assert pieces == @pieces
    assert {:ok, %{stop_reason: "max_tokens", content: content}} = Stream.result(stream)
    assert %{"name" => "press_keys", "input" => input} = List.last(content)
    assert input == %{}
  end

  describe "a second Claude, after the first one had to decline" do
    @takes_over %{
      type: "fallback",
      from: %{model: "claude-opus-5-6"},
      to: %{model: "claude-opus-5-5"},
      trigger: %{type: "refusal", category: "bio"}
    }

    test "success: the answer says who took over, and its text comes as always" do
      events = [
        %{
          type: "message_start",
          message: %{model: "claude-opus-5-5", usage: %{input_tokens: 25}}
        },
        %{type: "content_block_start", index: 0, content_block: @takes_over},
        %{type: "content_block_stop", index: 0},
        %{type: "content_block_start", index: 1, content_block: %{type: "text", text: ""}},
        %{
          type: "content_block_delta",
          index: 1,
          delta: %{type: "text_delta", text: "Lüfte gut."}
        },
        %{type: "content_block_stop", index: 1},
        %{type: "message_delta", delta: %{stop_reason: "end_turn"}, usage: %{output_tokens: 5}},
        %{type: "message_stop"}
      ]

      {pieces, stream} = read([bytes(events)])
      assert pieces == ["Lüfte gut."]
      assert Stream.second(stream) == "claude-opus-5-5"

      assert {:ok, %{stop_reason: "end_turn", content: [takes_over, text]}} =
               Stream.result(stream)

      assert %{"type" => "fallback", "to" => %{"model" => "claude-opus-5-5"}} = takes_over
      assert text == %{"type" => "text", "text" => "Lüfte gut."}
    end

    # The first one had thought, written a text, and called a tool. The API takes back only the text.
    test "success: when it takes over in the middle, what the first one thought and called goes, and its text stays" do
      {before, [_delta, _stop]} = Enum.split(@events, -2)

      events =
        before ++
          [
            %{type: "content_block_start", index: 4, content_block: @takes_over},
            %{type: "content_block_stop", index: 4},
            %{type: "content_block_start", index: 5, content_block: %{type: "text", text: ""}},
            %{
              type: "content_block_delta",
              index: 5,
              delta: %{type: "text_delta", text: " Fertig."}
            },
            %{type: "content_block_stop", index: 5},
            %{
              type: "content_block_start",
              index: 6,
              content_block: %{type: "tool_use", id: "toolu_3", name: "look", input: %{}}
            },
            %{type: "content_block_stop", index: 6},
            %{
              type: "message_delta",
              delta: %{stop_reason: "tool_use"},
              usage: %{output_tokens: 9}
            },
            %{type: "message_stop"}
          ]

      {pieces, stream} = read([bytes(events)])
      assert pieces == @pieces ++ [" Fertig."]

      assert {:ok, %{content: [first, %{"type" => "fallback"}, text, call]}} =
               Stream.result(stream)

      assert first == %{"type" => "text", "text" => "Ich mache lauter, für dich."}
      assert text == %{"type" => "text", "text" => " Fertig."}
      assert %{"type" => "tool_use", "id" => "toolu_3"} = call
    end

    test "success: with only one Claude, there is no second one" do
      {_pieces, stream} = read([bytes(@events)])
      assert Stream.second(stream) == nil
    end
  end

  # The API searches while the answer comes.
  describe "a search of the web" do
    @searched [
      %{type: "message_start", message: %{usage: %{input_tokens: 25, output_tokens: 1}}},
      %{
        type: "content_block_start",
        index: 0,
        content_block: %{type: "server_tool_use", id: "srv_1", name: "web_search", input: %{}}
      },
      %{
        type: "content_block_delta",
        index: 0,
        delta: %{type: "input_json_delta", partial_json: ~s({"query": "museum)}
      },
      %{
        type: "content_block_delta",
        index: 0,
        delta: %{type: "input_json_delta", partial_json: ~s( hours"})}
      },
      %{type: "content_block_stop", index: 0},
      %{
        type: "content_block_start",
        index: 1,
        content_block: %{type: "web_search_tool_result", tool_use_id: "srv_1", content: []}
      },
      %{type: "content_block_stop", index: 1},
      %{type: "content_block_start", index: 2, content_block: %{type: "text", text: ""}},
      %{
        type: "content_block_delta",
        index: 2,
        delta: %{type: "text_delta", text: "At six."}
      },
      %{
        type: "content_block_delta",
        index: 2,
        delta: %{type: "citations_delta", citation: %{url: "https://example.org/1"}}
      },
      %{
        type: "content_block_delta",
        index: 2,
        delta: %{type: "citations_delta", citation: %{url: "https://example.org/2"}}
      },
      %{type: "content_block_stop", index: 2},
      %{
        type: "message_delta",
        delta: %{stop_reason: "end_turn"},
        usage: %{output_tokens: 40, server_tool_use: %{web_search_requests: 1}}
      },
      %{type: "message_stop"}
    ]

    test "success: what it asked for is whole, and a text has each page that it is from" do
      {pieces, stream} = read([bytes(@searched)])

      assert {:ok, %{content: [search, _result, text], stop_reason: "end_turn"}} =
               Stream.result(stream)

      assert search["input"] == %{"query" => "museum hours"}
      assert text["text"] == "At six."

      assert text["citations"] == [
               %{"url" => "https://example.org/1"},
               %{"url" => "https://example.org/2"}
             ]

      assert Enum.join(pieces) == "At six."
      assert Stream.usage(stream)["server_tool_use"] == %{"web_search_requests" => 1}
    end

    # The API takes no search back that has no result.
    test "success: when a second Claude takes over, a search of the first one goes, unless it has its result" do
      fallback = [
        %{type: "content_block_start", index: 3, content_block: %{type: "fallback"}},
        %{type: "content_block_stop", index: 3}
      ]

      types = fn events ->
        {_pieces, stream} = read([bytes(events)])
        {:ok, %{content: content}} = Stream.result(stream)
        for %{"type" => type} <- content, do: type
      end

      {first, last} = Enum.split(@searched, -2)

      assert types.(first ++ fallback ++ last) ==
               ~w(server_tool_use web_search_tool_result text fallback)

      no_result = Enum.reject(first, &(&1[:index] == 1))
      assert types.(no_result ++ fallback ++ last) == ~w(text fallback)
    end
  end

  test "failure: the API can break off with a fault in the middle" do
    error = %{type: "overloaded_error", message: "Overloaded"}
    {pieces, stream} = read([bytes(Enum.take(@events, 9) ++ [%{type: "error", error: error}])])
    assert pieces == ["Ich mache "]

    assert Stream.result(stream) ==
             {:error, %{"type" => "overloaded_error", "message" => "Overloaded"}}
  end

  test "success: it knows how many tokens the answer used" do
    {_pieces, stream} = read([bytes(@events)])
    assert Stream.usage(stream) == %{"input_tokens" => 25, "output_tokens" => 89}
  end

  # A text of 28 letters, a call with 38, and some thinking with 7.
  test "success: until the last events come, it estimates how many tokens Claude wrote" do
    {_pieces, stream} = read([bytes(Enum.take(@events, 2))])
    assert Stream.usage(stream) == %{"input_tokens" => 25, "output_tokens" => 1}

    {_pieces, stream} = read([bytes(Enum.drop(@events, -2))])
    assert %{"input_tokens" => 25, "output_tokens" => estimate} = Stream.usage(stream)
    assert estimate in 15..40
  end

  test "success: a later number of the API replaces the first one, and null changes nothing" do
    delta = %{
      type: "message_delta",
      delta: %{stop_reason: "end_turn"},
      usage: %{input_tokens: nil, cache_read_input_tokens: 700, output_tokens: 90}
    }

    {_pieces, stream} = read([bytes(@events ++ [delta])])

    assert Stream.usage(stream) == %{
             "input_tokens" => 25,
             "cache_read_input_tokens" => 700,
             "output_tokens" => 90
           }
  end

  # The text of the answer, and the stream after it.
  defp read(parts) do
    Enum.reduce(parts, {[], Stream.new()}, fn bytes, {pieces, stream} ->
      {more, stream} = Stream.add(stream, bytes)
      {pieces ++ Enum.reject(more, &(&1 == "")), stream}
    end)
  end

  # Each block of the answer has begun, and nothing of it has come yet.
  defp started do
    starts = Enum.filter(@events, &(&1.type in ["message_start", "content_block_start"]))
    {_pieces, stream} = Stream.add(Stream.new(), bytes(starts))
    stream
  end

  # As the API writes them: the name of the event in a line of its own, then its data.
  defp bytes(events) do
    Enum.map_join(events, fn %{type: type} = event ->
      "event: #{type}\ndata: #{Jason.encode!(event)}\n\n"
    end)
  end
end
