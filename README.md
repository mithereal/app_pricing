# AppPricing

Standalone regional and purchasing-power-parity (PPP) pricing library for Elixir applications.

`AppPricing` aggregates **18 economic, income, housing, travel, digital parity, and fuel datasets** plus daily FX exchange rates via `Oban` workers, blends them using configurable **per-source weights**, **dampeners**, and **floor prices**, and stores computed tiers directly in your parent app's `Nebulex` cache (or a built-in `:ets` fallback).

It includes `AppPricing.scale_plans/3` to dynamically scale your existing subscription plans (supporting floats, `%Money{}` structs from `ex_money`, and Stripe-ready `:cents`) with automatic local currency conversion.

---

## 1. Installation in Your Parent App

Add `:app_pricing` to your parent application's `mix.exs`:

```elixir
defp deps do
  [
    {:app_pricing, github: "mithereal/ex_app_pricing"}
    # Or for local development alongside your parent repo:
    # {:app_pricing, path: "../app_pricing"}
  ]
end
```

Run `mix deps.get` in your parent app.

---

## 2. Parent App Configuration (`config/config.exs`)

Connect `:app_pricing` to your parent app's `Nebulex` cache module (optional) and register `AppPricing.Workers.SyncWorker` in your parent app's `Oban` cron schedule:

```elixir
# 1. Optional: Use your parent app's Nebulex cache directly for config & pricing tiers
config :app_pricing,
  nebulex_cache: MyApp.Cache,
  config_key: :regional_pricing

# 2. Schedule periodic dataset refreshes in your parent app's Oban config
config :my_app, Oban,
  repo: MyApp.Repo,
  plugins: [
    {Oban.Plugins.Cron,
     crontab: [
       # Full sync on the 1st of every month at 03:00 UTC
       {"0 3 1 * *", AppPricing.Workers.SyncWorker},
       # Optional: Weekly U.S. sync to refresh live fuel prices
       {"0 4 * * 1", AppPricing.Workers.SyncWorker, args: %{"scope" => "us_only"}}
     ]}
  ],
  queues: [default: 10]
```

*(Note: `:app_pricing` starts its own supervision tree automatically. If `nebulex_cache` is omitted, it falls back cleanly to `Application` env defaults and an internal `:ets` table.)*
## 3. Data Sources & Optional API Keys (18 Total)

**13 sources + daily FX rates run out of the box with zero API keys.** Optional keys below enrich calculations when set and are skipped cleanly when `nil`.

### U.S. State Sources (8)
- `bea_rpp` — BEA Regional Price Parities via St. Louis Fed (`FRED` CSV, *Keyless*)
- `fred_pcpi` — State Per Capita Personal Income (`FRED` CSV, *Keyless*)
- `gas_price` — GasBuddy GraphQL (`ex_gasbuddy`) with AAA (`gasrate`) fallback (*Keyless*)
- `census_income` — U.S. Census ACS Median Household Income (*Optional free key:* [Census API Signup](https://census.gov))
- `eia_gas` — U.S. EIA Weekly Retail Gasoline (*Optional free key:* [EIA OpenData](https://eia.gov))
- `gsa_lodging` — OpenGSA Per Diem Lodging Rates (*Optional free key:* [OpenGSA API](https://gsa.gov))
- `hud_fmr` — HUD Fair Market Rents 2BR (*Optional free token:* [HUD User API](https://huduser.gov))

### International Country Sources (10 + FX Rates)
- `world_bank_ppp`, `world_bank_gas`, `world_bank_gdp_ppp` — World Bank Indicators API (*Keyless*)
- `steam_digital` — Digital / Steam Regional Price Parity (*Keyless*)
- `big_mac` — The Economist Big Mac Index CSV (*Keyless*)
- `oecd_pli` — OECD Comparative Price Levels (*Keyless*)
- `imf_ppp` — IMF WEO Implied PPP (`PPPEX`) (*Keyless*)
- `eurostat_pli` — Eurostat Comparative Price Levels (*Keyless*)
- `fx_rates` — Daily USD FX Exchange Rates via `://er-api.com` with Big Mac `dollar_ex` fallback (*Keyless*)
- `numbeo_cpi` — Numbeo Consumer Price Index (*Optional paid key:* [Numbeo API](https://numbeo.com))
- `global_petrol` — GlobalPetrolPrices Retail Gasoline (*Optional paid key:* [GlobalPetrolPrices](https://globalpetrolprices.com))

---

## 4. Runtime Rules & Per-Source Weighting

Seed or update your pricing rules in your parent app's `Nebulex` cache (or `AppPricing.Config.put/1`). Set any source weight to `0` to exclude it from scoring:

```elixir
MyApp.Cache.put(:regional_pricing, %{
  base_usd_price: 100.00,
  min_floor_price: 25.00,
  us_dampener: 0.75,           # 0.0 = flat national price, 1.0 = full raw index swing
  intl_dampener: 0.65,
  gsa_api_key: System.get_env("GSA_API_KEY"),
  hud_api_token: System.get_env("HUD_API_TOKEN"),
  census_api_key: System.get_env("CENSUS_API_KEY"),
  eia_api_key: System.get_env("EIA_API_KEY"),
  numbeo_api_key: System.get_env("NUMBEO_API_KEY"),
  global_petrol_api_key: System.get_env("GLOBAL_PETROL_API_KEY"),
  us_weights: %{bea_rpp: 3.0, fred_pcpi: 2.0, census_income: 2.0, gas_price: 1.0},
  intl_weights: %{world_bank_ppp: 3.0, steam_digital: 2.5, oecd_pli: 2.0, big_mac: 1.0},
  intl_regions: %{
    "EU_WEST" => ["DEU", "FRA", "NLD", "ESP", "ITA", "GBR"],
    "LATAM"   => ["BRA", "MEX", "COL", "ARG", "CHL"],
    "APAC"    => ["JPN", "KOR", "AUS", "SGP", "IND"]
  }
})

# Trigger an immediate Oban sync
%{} |> AppPricing.Workers.SyncWorker.new() |> Oban.insert()
```
## 5. Scaling Your Web Plans (`Money`, Currency Conversion & Stripe Cents)

Pass your existing base plans (as `%Money{}` structs from `ex_money` or plain floats) and the visitor's location to `AppPricing.scale_plans/3`:

```elixir
base_plans = %{
  starter: Money.new(:USD, "19.00"),
  pro: Money.new(:USD, "49.00"),
  team: Money.new(:USD, "149.00")
}

# 1. U.S. visitor in Arizona (keeps USD, applies US-AZ multiplier & charm rounding)
AppPricing.scale_plans(base_plans, %{country: "US", region: "AZ"})
# => %{region: "US-AZ", multiplier: 0.965, currency: "USD", fx_rate: 1.0,
#      plans: %{starter: Money.new(:USD, "17.99"), pro: Money.new(:USD, "46.99"), team: Money.new(:USD, "143.99")}}

# 2. International visitor in Brazil (auto-converts to BRL using cached FX rates)
ui = AppPricing.scale_plans(base_plans, %{country: "BR"}, min_ratio: 0.45, rounding: :charm)
# => %{region: "LATAM", multiplier: 0.72, currency: "BRL", fx_rate: 5.05,
#      plans: %{starter: Money.new(:BRL, "68.99"), pro: Money.new(:BRL, "177.99"), team: Money.new(:BRL, "541.99")}}

# 3. Convert any `%Money{}` struct or amount into Stripe-ready integer cents
AppPricing.to_stripe_cents(ui.plans.pro)
# => 17799

# Or request Stripe cents directly (automatically handles zero-decimal currencies like JPY)
AppPricing.scale_plans(base_plans, %{country: "JP"}, format: :cents)
# => %{region: "APAC", multiplier: 0.81, currency: "JPY", fx_rate: 150.2, plans: %{starter: 2310, pro: 5960, team: 18130}}
```

### Phoenix Plug & Stripe Checkout Integration

```elixir
# 1. Detect visitor geo from CDN headers (Cloudflare / Fly.io / Fastly) in a Phoenix Plug
def call(conn, _opts) do
  country = Plug.Conn.get_req_header(conn, "cf-ipcountry") |> List.first() || "US"
  state = Plug.Conn.get_req_header(conn, "cf-region-code") |> List.first()

  base_plans = %{starter: Money.new(:USD, "19.00"), pro: Money.new(:USD, "49.00")}
  pricing = AppPricing.scale_plans(base_plans, %{country: country, region: state})

  conn
  |> Plug.Conn.assign(:regional_pricing, pricing)
  |> Plug.Conn.assign(:plans, pricing.plans)
end

# 2. Create a dynamic Stripe Checkout Session using `to_stripe_cents/1`
selected_money = conn.assigns.plans.pro

Stripe.Checkout.Session.create(%{
  mode: "subscription",
  line_items: [
    %{
      quantity: 1,
      price_data: %{
        currency: String.downcase(Atom.to_string(selected_money.currency)),
        unit_amount: AppPricing.to_stripe_cents(selected_money),
        recurring: %{interval: "month"},
        product_data: %{name: "Pro Plan (#{conn.assigns.regional_pricing.region})"}
      }
    }
  ],
  success_url: "https://myapp.com",
  cancel_url: "https://myapp.com"
})
```

---

## 6. Direct Cache Lookups & Testing

```elixir
{:ok, az} = AppPricing.get_us_state_price("AZ")
{:ok, latam} = AppPricing.get_intl_region_price("LATAM")
{:ok, brazil} = AppPricing.get_price_for_country("BRA")
AppPricing.dump_cache()
```

Run the standalone offline test suite inside the `app_pricing` repo:

```bash
mix deps.get
mix test
```
