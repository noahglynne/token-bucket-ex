# token-bucket-ex

A small token bucket rate limiter for Elixir, backed by one `GenServer`.

## Why

Rate limiting is a stateful decision: "does this caller have budget left right now?"
Serialising that decision through a single process keeps the arithmetic honest and
makes the failure mode trivial to reason about. No ETS races, no lock ordering, no
partial updates. Throughput is bounded by one process, which is plenty for the
per-API-key and per-user limits this library targets.

## Install

Add the dependency from GitHub (Hex release not published yet):

```elixir
def deps do
  [
    {:token_bucket_ex, github: "noahglynne/token-bucket-ex"}
  ]
end
```

Then `mix deps.get`. The library needs Elixir 1.15 or later and has no runtime
dependencies beyond Logger.

## Usage

`TokenBucket` starts under its own application supervisor with defaults
(capacity 10, refill 2 tokens per second). You can also start an isolated
instance with your own settings:

```elixir
{:ok, limiter} =
  TokenBucket.start_link(name: :api_limiter, capacity: 20, refill_rate: 5, interval: 1000)

TokenBucket.allow?(:user_42, 1, :api_limiter)
#=> true
TokenBucket.allow?(:user_42, 1, :api_limiter)
#=> true
TokenBucket.tokens(:user_42, :api_limiter)
#=> 17.5
TokenBucket.reset(:user_42, :api_limiter)
#=> :ok
```

- `allow?(bucket, cost \\ 1, server \\ TokenBucket)` charges `cost` tokens if enough
  are available and returns a boolean. Unknown buckets start full.
- `tokens(bucket, server \\ TokenBucket)` returns the current (refilled) balance.
- `reset(bucket, server \\ TokenBucket)` drops a bucket's state; the next call starts
  it at full capacity.
- `sweep(server \\ TokenBucket)` drops every bucket untouched for at least
  `:idle_ttl` milliseconds and returns the count removed.

When `:idle_ttl` is set, `TokenBucket.Sweeper` can call `sweep/1` on a timer so
long-lived servers do not accumulate one map entry per key forever:

```elixir
{TokenBucket, name: :api_limiter, idle_ttl: 300_000}
{TokenBucket.Sweeper, name: :api_sweeper, server: :api_limiter, interval: 60_000}
```

The default application tree runs both children, with a five-minute idle TTL and
a one-minute sweep interval. A bucket's idle clock is refreshed on every `allow?/3`
and `tokens/2` call.

`capacity` is the maximum balance, `refill_rate` is the number of tokens added per
`interval` milliseconds. A bucket refills continuously based on monotonic time, not
in discrete ticks, so a bucket is never "almost" refilled at a boundary.

## Supervision and failure semantics

- The default tree has two children of `TokenBucket.Supervisor`, started by
  `TokenBucket.Application` with strategy `:one_for_one`: `TokenBucket` and
  `TokenBucket.Sweeper`.
- `TokenBucket.Sweeper` is a leaf process with no bucket state. If the limiter is
  restarting when a sweep fires, the sweeper catches the exit and retries on the
  next interval, so a limiter crash does not cascade into the sweeper.
- `TokenBucket` is a `GenServer` with no linked helpers and no side effects in
  `handle_call`: the only state is the `buckets` map.
- If the process crashes, the supervisor restarts it with an empty bucket map.
  All counters reset to full capacity. Callers that were waiting on a `call`
  exit with the usual `GenServer.call/3` exit reason; callers retry or fall through
  to their own error handling.
- Reconfiguration is a restart: the settings are read once in `init/1`. `init/1`
  returns `{:stop, :invalid_config}` when capacity, refill rate, or interval is not
  positive, which surfaces as a supervisor child-start error rather than a silently
  broken limiter.
- Limits are process-local per bucket key and live only in memory; they do not
  survive a node restart or coordinate across nodes.

## Layout

```
lib/token_bucket.ex             # GenServer: bucket state, refill math, public API
lib/token_bucket/sweeper.ex     # periodic idle bucket sweeper
lib/token_bucket/application.ex # OTP application and one_for_one supervisor
test/token_bucket_test.exs      # capacity, refill, and reset behaviour
test/token_bucket/sweeper_test.exs # idle TTL and sweeper behaviour
mix.exs                         # project definition
```

## License

MIT, see `LICENSE`.
