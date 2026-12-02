defmodule AppPricing.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      AppPricing.Cache
    ]

    opts = [strategy: :one_for_one, name: AppPricing.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
