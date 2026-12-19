defmodule TokenBucket.Sweeper do
  @moduledoc """
  Periodically calls `TokenBucket.sweep/1` on a limiter server.

  The sweeper is a leaf process: if the limiter is restarting, sweep calls exit
  and are ignored, and the next tick tries again. It holds no bucket state, so
  restarting it never changes rate limiting decisions.
  """

  use GenServer

  @doc """
  Starts a sweeper.

  Options:

    * `:server` - name or pid of the `TokenBucket` server (required)
    * `:interval` - milliseconds between sweeps, defaults to `60_000`
    * `:name` - registered process name, defaults to `TokenBucket.Sweeper`
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    server = Keyword.fetch!(opts, :server)
    interval = Keyword.get(opts, :interval, 60_000)
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, %{server: server, interval: interval}, name: name)
  end

  @impl true
  def init(state) do
    if state.interval > 0 do
      schedule(state.interval)
      {:ok, state}
    else
      {:stop, :invalid_interval}
    end
  end

  @impl true
  def handle_info(:sweep, state) do
    try do
      TokenBucket.sweep(state.server)
    catch
      :exit, _reason -> :ok
    end

    schedule(state.interval)
    {:noreply, state}
  end

  defp schedule(interval), do: Process.send_after(self(), :sweep, interval)
end
