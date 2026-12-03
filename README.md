# AppPricing

Standalone regional and purchasing-power-parity (PPP) pricing library for Elixir applications.

`AppPricing` aggregates **18 economic, income, housing, travel, digital parity, and fuel datasets** plus daily FX exchange rates via `Oban` workers, blends them using configurable **per-source weights**, **dampeners**, and **floor prices**, and stores computed tiers directly in your parent app's `Nebulex` cache (or a built-in `:ets` fallback).

It includes `AppPricing.scale_plans_for_conn/3` and `AppPricing.scale_plans/3` to detect visitor geolocation (**Oracle Cloud OCI**, **Cloudflare/CDN**, or local **MaxMind `Geolix`**) and dynamically scale your existing subscription plans (supporting `%Money{}` structs from `ex_money`, floats, and Stripe-ready `:cents`) with automatic local currency conversion.

---

## 1. Installation in Your Parent App

Add `:app_pricing` (and any optional integrations your parent app uses) to your parent application's `mix.exs`:

```elixir
defp deps do
  [
    {:app_pricing, github: "mithereal/ex_app_pricing"},
    # Optional: if using %Money{} structs in your parent app
    {:ex_money, "~> 5.18"},
    # Optional: if running directly on an OCI Compute VM without WAF/CDN headers
    {:geolix, "~> 2.0"},
    {:geolix_adapter_mmdb2, "~> 0.6.0"},
    # Optional: if pulling economic baseline overrides from ConCache via :config_provider
    {:con_cache, "~> 1.1"}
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
  # Optional: Custom provider module implementing `AppPricing.Dataset.Behaviour`
  # config_provider: MyApp.PricingDatasetProvider,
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

### Custom Economic Baseline Provider (Optional)

If you want to override default U.S. or global economic baselines dynamically from your parent app (such as from `ConCache` or `Application` config), implement `AppPricing.Dataset.Behaviour` and pass the module to `:config_provider`. Any key returning `nil` falls back to `AppPricing.Config` defaults.

Supported keys:
* `:us_conus_gsa_lodging` (default: `110.0`)
* `:us_median_2br_rent` (default: `1_450.0`)
* `:fallback_us_gas_price` (default: `3.45`)
* `:fallback_us_pcpi` (default: `70_000.0`)
* `:fallback_us_census_income` (default: `78_500.0`)
* `:fallback_us_wb_gas_liter` (default: `0.95`)
* `:fallback_us_wb_gdp_ppp` (default: `85_000.0`)

```elixir
defmodule MyApp.PricingDatasetProvider do
  @behaviour AppPricing.Dataset.Behaviour

  @impl true
  def get(key) do
    ConCache.get(:my_parent_cache, key) || Application.get_env(:my_app, key)
  end
end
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
---

## 4. Basic Usage

Scale your subscription plans automatically from a `Plug.Conn` (detecting visitor location via Render/Cloudflare, OCI, AWS CloudFront, Azure, Vercel/Edge, or MaxMind `Geolix`) or explicitly with a `geo` map:

```elixir
plans = %{
  starter: 29.00,
  pro: 99.00
}

# 1. Detect location automatically from Plug.Conn headers / IP
# Returns %{geo: %{country: "BR", region: "SP", source: :render}, currency: "BRL", plans: %{starter: ..., pro: ...}}
scaled = AppPricing.scale_plans_for_conn(plans, conn)

# Or format directly as Stripe-ready integer cents:
scaled_cents = AppPricing.scale_plans_for_conn(plans, conn, format: :cents)
# => %{currency: "BRL", plans: %{starter: 9850, pro: 33640}, ...}

# 2. Or scale explicitly with a geo map (2-letter ISO country code / U.S. state code)
AppPricing.scale_plans(plans, %{country: "DE"})
AppPricing.scale_plans(plans, %{country: "US", region: "CA"})

# 3. Inspect cached regional pricing directly
{:ok, az_pricing} = AppPricing.get_us_state_price("AZ")
{:ok, de_pricing} = AppPricing.get_price_for_country("DEU")
```
### API Keys & Pricing Overrides (Optional)

You can configure data-source API keys, floor prices, dampeners, or custom source weights in `config/runtime.exs` (under `:defaults`) or dynamically at runtime via `AppPricing.Config.put/1`:

```elixir
# config/runtime.exs
config :app_pricing, :defaults,
  base_usd_price: 100.00,
  min_floor_price: 25.00,
  us_dampener: 0.75,
  intl_dampener: 0.65,
  gsa_api_key: System.get_env("GSA_API_KEY"),
  hud_api_token: System.get_env("HUD_API_TOKEN"),
  census_api_key: System.get_env("CENSUS_API_KEY"),
  eia_api_key: System.get_env("EIA_API_KEY"),
  numbeo_api_key: System.get_env("NUMBEO_API_KEY"),
  global_petrol_api_key: System.get_env("GLOBAL_PETROL_API_KEY")
```

