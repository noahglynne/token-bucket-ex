defmodule TokenBucket do
  @moduledoc """
  A token bucket rate limiter backed by a single `GenServer`.

  Each bucket key has a balance capped at `:capacity` and refills continuously at
  `:refill_rate` tokens per `:interval` milliseconds. A call to `allow?/3` is
  serialised through one process, so concurrent callers cannot overspend a bucket.
  State is in memory only; a restart resets every bucket to full capacity.
  """

  use GenServer

  @type bucket :: term()
  @type server :: GenServer.server()

  @doc """
  Starts a token bucket server.

  Options:

    * `:name` - registered process name, defaults to `TokenBucket`
    * `:capacity` - maximum tokens per bucket, defaults to `10`
    * `:refill_rate` - tokens added per `:interval`, defaults to `2`
    * `:interval` - refill period in milliseconds, defaults to `1000`
    * `:idle_ttl` - drop buckets untouched for this many milliseconds, or `nil` to
      keep them forever; defaults to `nil`
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc """
  Charges `cost` tokens from `bucket` if the balance allows it.

  Returns `true` when the charge succeeds and `false` when the bucket has fewer
  than `cost` tokens. Unknown buckets start at full capacity.
  """
  @spec allow?(bucket(), number(), server()) :: boolean()
  def allow?(bucket, cost \\ 1, server \\ __MODULE__)
      when is_number(cost) and cost > 0 do
    GenServer.call(server, {:allow?, bucket, cost})
  end

  @doc """
  Returns the current balance for `bucket` after refilling up to now.
  """
  @spec tokens(bucket(), server()) :: float()
  def tokens(bucket, server \\ __MODULE__) do
    GenServer.call(server, {:tokens, bucket})
  end

  @doc """
  Removes `bucket` from the server. The next check starts it at full capacity.
  """
  @spec reset(bucket(), server()) :: :ok
  def reset(bucket, server \\ __MODULE__) do
    GenServer.call(server, {:reset, bucket})
  end

  @doc """
  Removes every bucket that has been untouched for at least `:idle_ttl`.

  Returns the number of removed buckets. Without `:idle_ttl` configured this is
  always `0` and no state changes.
  """
  @spec sweep(server()) :: non_neg_integer()
  def sweep(server \\ __MODULE__) do
    GenServer.call(server, :sweep)
  end

  @impl true
  def init(opts) do
    capacity = Keyword.get(opts, :capacity, 10)
    refill_rate = Keyword.get(opts, :refill_rate, 2)
    interval = Keyword.get(opts, :interval, 1000)
    idle_ttl = Keyword.get(opts, :idle_ttl)

    ttl_valid = is_nil(idle_ttl) or idle_ttl > 0

    if capacity > 0 and refill_rate > 0 and interval > 0 and ttl_valid do
      {:ok,
       %{
         capacity: capacity * 1.0,
         refill_rate: refill_rate * 1.0,
         interval: interval,
         idle_ttl: idle_ttl,
         buckets: %{}
       }}
    else
      {:stop, :invalid_config}
    end
  end

  @impl true
  def handle_call({:allow?, bucket, cost}, _from, state) do
    {balance, state} = refill(bucket, state)

    if balance >= cost do
      {:reply, true, put_balance(bucket, balance - cost, state)}
    else
      {:reply, false, put_balance(bucket, balance, state)}
    end
  end

  def handle_call({:tokens, bucket}, _from, state) do
    {balance, state} = refill(bucket, state)
    {:reply, balance, put_balance(bucket, balance, state)}
  end

  def handle_call({:reset, bucket}, _from, state) do
    {:reply, :ok, %{state | buckets: Map.delete(state.buckets, bucket)}}
  end

  def handle_call(:sweep, _from, %{idle_ttl: nil} = state) do
    {:reply, 0, state}
  end

  def handle_call(:sweep, _from, state) do
    now = now_ms()

    {stale, fresh} =
      Enum.split_with(state.buckets, fn {_bucket, %{updated_at: updated_at}} ->
        now - updated_at >= state.idle_ttl
      end)

    {:reply, length(stale), %{state | buckets: Map.new(fresh)}}
  end

  defp refill(bucket, state) do
    case Map.fetch(state.buckets, bucket) do
      {:ok, %{balance: balance, updated_at: updated_at}} ->
        elapsed = max(now_ms() - updated_at, 0)
        added = elapsed * state.refill_rate / state.interval
        {min(balance + added, state.capacity), state}

      :error ->
        {state.capacity, state}
    end
  end

  defp put_balance(bucket, balance, state) do
    buckets = Map.put(state.buckets, bucket, %{balance: balance, updated_at: now_ms()})
    %{state | buckets: buckets}
  end

  defp now_ms, do: System.monotonic_time(:millisecond)
end
