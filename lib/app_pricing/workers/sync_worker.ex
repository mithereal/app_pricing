defmodule AppPricing.Workers.SyncWorker do
  use Oban.Worker,
    queue: :default,
    max_attempts: 3,
    unique: [period: 300, states: [:available, :scheduled, :executing, :retryable]]

  @impl Oban.Worker
  def perform(job) do
    if Application.get_env(:app_pricing, :enable_worker, true) do
      run_sync(job.args)
    else
      :ok
    end
  end

  defp run_sync(%{"scope" => "us_only"}), do: AppPricing.sync_all_us_states()
  defp run_sync(%{"scope" => "intl_only"}), do: AppPricing.sync_all_intl_regions()
  defp run_sync(_) do
    :ok = AppPricing.sync_all_us_states()
    AppPricing.sync_all_intl_regions()
  end
end