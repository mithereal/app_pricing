# AppPricing

Standalone regional and purchasing-power-parity (PPP) pricing library for Elixir applications.

`AppPricing` aggregates **18 economic, income, housing, travel, digital parity, and fuel datasets** plus daily FX exchange rates via `Oban` workers, blends them using configurable **per-source weights**, **dampeners**, and **floor prices**, and stores computed tiers directly in your parent app's `Nebulex` cache (or a built-in `:ets` fallback).

It includes `AppPricing.scale_plans_for_conn/3` and `AppPricing.scale_plans/3` to detect visitor geolocation (**Oracle Cloud OCI**, **Cloudflare/CDN**, or local **MaxMind `Geolix`**) and dynamically scale your existing subscription plans (supporting `%Money{}` structs from `ex_money`, floats, and Stripe-ready `:cents`) with automatic local currency conversion.

---

## 1. Installation in Your Parent App

Add `:app_pricing` (and optionally `:ex_money` / `:geolix` if using them) to your parent application's `mix.exs`:

```elixir
defp deps do
  [
    {:app_pricing, github: "mithereal/ex_app_pricing"},
    # Optional: if using %Money{} structs in your parent app
    {:ex_money, "~> 5.18"},
    # Optional: if running directly on an OCI Compute VM without WAF/CDN headers
    {:geolix, "~> 2.0"},
    {:geolix_adapter_mmdb2, "~> 0.6.0"}
  ]
end
```

---

## 2. Parent App Configuration (`config/config.exs`)

`:app_pricing` starts its own `AppPricing.Application` supervision tree automatically (which manages the `:ets` fallback cache if `nebulex_cache` is not set and optionally warms the cache on boot).

```elixir
config :app_pricing,
  # Optional: Use your parent app's Nebulex cache directly
  nebulex_cache: MyApp.Cache,
  config_key: :regional_pricing,
  # Worker & Boot Warming Flags:
  enable_worker: true,      # Set to `false` to disable Oban worker execution (e.g., in dev/test)
  warm_on_boot: true,       # Automatically enqueues a sync on boot if the cache is empty
  oban_instance: Oban,      # Name of your parent app's Oban instance
  # Geolocation Strategy (:auto, :oci, :cloudflare, or :geolix)
  geo_strategy: :auto

# Schedule periodic refreshes in your parent app's Oban cron (only runs when `enable_worker: true`)
config :my_app, Oban,
  repo: MyApp.Repo,
  plugins: [
    {Oban.Plugins.Cron,
     crontab: [
       {"0 3 1 * *", AppPricing.Workers.SyncWorker},
       {"0 4 * * 1", AppPricing.Workers.SyncWorker, args: %{"scope" => "us_only"}}
     ]}
  ],
  queues: [default: 10]
```

---

## 3. Admin Phoenix LiveView Dashboard (`mix app_pricing.gen.live`)

Generate a ready-to-use Phoenix LiveView page inside your parent app to inspect cached U.S. states, international regions, active sources, and trigger manual syncs:

```bash
# Generates lib/my_app_web/regional_pricing_live.ex (or pass a custom module name)
mix app_pricing.gen.live
```

Then mount it inside an admin `live_session` in your `router.ex`:

```elixir
live_session :admin, on_mount: [{MyAppWeb.UserAuth, :ensure_authenticated}] do
  live "/admin/regional-pricing", MyAppWeb.RegionalPricingLive
end
```
