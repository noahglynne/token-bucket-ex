defmodule TokenBucket.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      {TokenBucket, name: TokenBucket, capacity: 10, refill_rate: 2, interval: 1000}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: TokenBucket.Supervisor)
  end
end
