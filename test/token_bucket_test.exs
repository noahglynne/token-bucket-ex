defmodule TokenBucketTest do
  use ExUnit.Case, async: true

  setup do
    name = :"token_bucket_#{System.unique_integer([:positive])}"

    start_supervised!(
      {TokenBucket, name: name, capacity: 2, refill_rate: 2, interval: 1000}
    )

    %{server: name}
  end

  test "allows up to capacity then rejects", %{server: server} do
    assert TokenBucket.allow?(:user, 1, server)
    assert TokenBucket.allow?(:user, 1, server)
    refute TokenBucket.allow?(:user, 1, server)
  end

  test "rejects a cost larger than the current balance without charging", %{server: server} do
    refute TokenBucket.allow?(:user, 3, server)
    assert TokenBucket.tokens(:user, server) == 2.0
    assert TokenBucket.allow?(:user, 1, server)
  end

  test "refills continuously over time", %{server: server} do
    assert TokenBucket.allow?(:user, 2, server)
    refute TokenBucket.allow?(:user, 1, server)

    Process.sleep(600)

    assert TokenBucket.tokens(:user, server) >= 1.0
    assert TokenBucket.allow?(:user, 1, server)
  end

  test "buckets are independent", %{server: server} do
    assert TokenBucket.allow?(:alice, 2, server)
    refute TokenBucket.allow?(:alice, 1, server)
    assert TokenBucket.allow?(:bob, 2, server)
  end

  test "reset restores full capacity", %{server: server} do
    assert TokenBucket.allow?(:user, 2, server)
    assert :ok = TokenBucket.reset(:user, server)
    assert TokenBucket.allow?(:user, 2, server)
  end
end
