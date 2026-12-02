defmodule AppPricing.Workers.SyncWorker do
  use Oban.Worker, queue: :default, max_attempts: 3

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"scope" => "us_only"}}), do: AppPricing.sync_all_us_states()
  def perform(%Oban.Job{args: %{"scope" => "intl_only"}}), do: AppPricing.sync_all_intl_regions()
  def perform(_job) do
    :ok = AppPricing.sync_all_us_states()
    AppPricing.sync_all_intl_regions()
  end
end
