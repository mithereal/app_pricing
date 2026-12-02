# AppPricing

Standalone regional and purchasing-power-parity (PPP) pricing library for Elixir applications.

`AppPricing` fetches live economic, housing, travel, and fuel cost datasets via `Oban` workers, blends them using configurable dampeners and floor prices, and stores the computed price tiers directly in your parent app's `Nebulex` cache (or a built-in `:ets` fallback cache when `Nebulex` is not configured).

---

## Features

- **U.S. State-by-State Pricing:** Blends BEA Regional Price Parities (`FRED` CSV), live pump prices (`ex_gasbuddy` primary with automatic `gasrate` fallback), and optional `GSA` Per Diem lodging and `HUD` Fair Market Rent baselines.
- **Configurable International Areas:** Groups 3-letter country ISO codes into custom commercial regions (e.g., `EU_WEST`, `LATAM`, `APAC`) using The Economist's Big Mac Index, World Bank PPP ratios, and OECD Comparative Price Levels.
- **First-Class Parent Cache Integration:** Uses your host application's `Nebulex` cache module directly for both configuration and computed pricing tiers, or falls back automatically to an internal `:ets` table.
- **Margin Protection:** Applies a configurable dampener (`0.0` to `1.0`) toward your base USD price and enforces a hard minimum floor price.

---

## Installation

Add `:app_pricing` to your parent application's `mix.exs`:

```elixir
defp deps do
  [
    {:app_pricing, github: "your-org/app_pricing"}
    # Or for local development:
    # {:app_pricing, path: "../app_pricing"}
  ]
end
```

Run `mix deps.get` to fetch `:app_pricing` and its dependencies.

---

## Configuration

In your parent application's `config/config.exs`, point `:app_pricing` to your `Nebulex` cache module (optional) and schedule `AppPricing.Workers.SyncWorker` in your parent app's `Oban` cron configuration:

```elixir
# 1. Optional: Connect to your parent app's Nebulex cache
config :app_pricing,
  nebulex_cache: MyApp.Cache,
  config_key: :regional_pricing

# 2. Schedule periodic dataset refreshes in your parent app's Oban config
config :my_app, Oban,
  repo: MyApp.Repo,
  plugins: [
    {Oban.Plugins.Cron,
     crontab: [
       {"0 3 1 * *", AppPricing.Workers.SyncWorker}
     ]}
  ],
  queues: [default: 10]
```

*(Note: `:app_pricing` starts its own OTP supervision tree automatically. If `nebulex_cache` is omitted, it falls back to `Application` env defaults and an internal `:ets` store.)*

---

## Usage

### 1. Configure Pricing Rules & Trigger a Sync

```elixir
# Store config in your parent app's Nebulex cache (or via AppPricing.Config.put/1)
MyApp.Cache.put(:regional_pricing, %{
  base_usd_price: 100.00,
  min_floor_price: 25.00,
  us_dampener: 0.75,
  intl_dampener: 0.65,
  gsa_api_key: System.get_env("GSA_API_KEY"),     # Optional: https://gsa.gov
  hud_api_token: System.get_env("HUD_API_TOKEN"), # Optional: https://huduser.gov
  intl_regions: %{
    "EU_WEST" => ["DEU", "FRA", "NLD", "ESP", "ITA", "GBR"],
    "LATAM"   => ["BRA", "MEX", "COL", "ARG", "CHL"],
    "APAC"    => ["JPN", "KOR", "AUS", "SGP", "IND"]
  }
})

# Enqueue a full sync via Oban
%{} |> AppPricing.Workers.SyncWorker.new() |> Oban.insert()

# Or sync a single scope
%{"scope" => "us_only"} |> AppPricing.Workers.SyncWorker.new() |> Oban.insert()
%{"scope" => "intl_only"} |> AppPricing.Workers.SyncWorker.new() |> Oban.insert()
```

### 2. Query Cached Rates at Checkout

```elixir
{:ok, az_pricing} = AppPricing.get_us_state_price("AZ")
{:ok, latam_pricing} = AppPricing.get_intl_region_price("LATAM")
{:ok, brazil_pricing} = AppPricing.get_price_for_country("BRA")

# Inspect all cached states and regions
AppPricing.dump_cache()
```

---

## Standalone Library Testing

Inside the `app_pricing` repository, run the offline test suite (powered by `Req.Test` and `Mox`):

```bash
mix deps.get
mix test
```
