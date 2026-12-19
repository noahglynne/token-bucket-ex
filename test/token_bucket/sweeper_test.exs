defmodule TokenBucket.SweeperTest do
  use ExUnit.Case, async: true

  defp limiter_name, do: :"limiter_#{System.unique_integer([:positive])}"

  test "sweep removes buckets idle past idle_ttl" do
    name = limiter_name()

    start_supervised!(
      {TokenBucket, name: name, capacity: 1, refill_rate: 1, interval: 1000, idle_ttl: 50}
    )

    assert TokenBucket.allow?(:user, 1, name)
    Process.sleep(90)

    assert TokenBucket.sweep(name) == 1
    assert TokenBucket.sweep(name) == 0
  end

  test "sweep is a no-op when idle_ttl is not configured" do
    name = limiter_name()

    start_supervised!({TokenBucket, name: name, capacity: 1, refill_rate: 1, interval: 1000})

    assert TokenBucket.allow?(:user, 1, name)
    Process.sleep(30)
    assert TokenBucket.sweep(name) == 0
  end

  test "sweeper drops stale buckets on its interval" do
    name = limiter_name()
    sweeper = :"sweeper_#{System.unique_integer([:positive])}"

    start_supervised!(
      {TokenBucket, name: name, capacity: 1, refill_rate: 1, interval: 1000, idle_ttl: 40}
    )

    start_supervised!({TokenBucket.Sweeper, name: sweeper, server: name, interval: 15})

    assert TokenBucket.allow?(:user, 1, name)
    Process.sleep(120)

    assert :sys.get_state(name).buckets == %{}
  end

  test "sweeper survives a limiter restart" do
    name = limiter_name()
    sweeper = :"sweeper_#{System.unique_integer([:positive])}"

    limiter =
      start_supervised!(
        {TokenBucket, name: name, capacity: 1, refill_rate: 1, interval: 1000, idle_ttl: 40}
      )

    start_supervised!({TokenBucket.Sweeper, name: sweeper, server: name, interval: 15})

    Process.exit(limiter, :kill)
    Process.sleep(60)

    assert Process.alive?(Process.whereis(sweeper))
  end
end
