# A test that waits for a message gets many seconds, so that a busy machine does not fail it. While several suites
# start at once, a connection to this very machine has taken more than 5. A test that passes takes no longer for that.
ExUnit.start(assert_receive_timeout: 30_000)
