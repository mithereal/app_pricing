# lib/app_pricing/application.ex
defmodule AppPricing.Application do
  @moduledoc """
  OTP Application entrypoint for AppPricing.
  Starts the fallback ETS cache (if no parent Nebulex cache is configured) and
  optionally triggers an initial Oban sync when `:enable_worker` is true.
  """
  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        AppPricing.Cache,
        maybe_boot_sync_task()
      ]
      |> Enum.reject(&is_nil/1)

    opts = [strategy: :one_for_one, name: AppPricing.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp maybe_boot_sync_task do
    if Application.get_env(:app_pricing, :enable_worker, false) and
         Application.get_env(:app_pricing, :warm_on_boot, true) do
      {Task, fn -> warm_cache_on_boot() end}
    end
  end

  defp warm_cache_on_boot do
    # Wait briefly so parent app's Nebulex cache & Oban supervisor finish starting
    Process.sleep(1_500)

    if AppPricing.dump_cache() == %{} do
      oban_name = Application.get_env(:app_pricing, :oban_instance, Oban)
      job = AppPricing.Workers.SyncWorker.new(%{})

      if Code.ensure_loaded?(Oban) and Process.whereis(oban_name) do
        apply(Oban, :insert, [oban_name, job])
      end
    end
  end
end