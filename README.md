# AppPricing

Standalone regional and purchasing-power-parity (PPP) pricing library for Elixir applications.

`AppPricing` aggregates **18 economic, income, housing, travel, digital parity, and fuel datasets** via `Oban` workers, blends them using configurable **per-source weights**, **dampeners**, and **floor prices**, and stores computed tiers in your parent app's `Nebulex` cache (or a built-in `:ets` fallback).

## Installation

Add `:app_pricing` to your parent application's `mix.exs`:

```elixir
defp deps do
  [
    {:app_pricing, github: "your-org/app_pricing"}
    # Or locally: {:app_pricing, path: "../app_pricing"}
  ]
end
```

## Data Sources & API Keys (18 Total)

**13 sources run out of the box with zero API keys.** Optional keys below enrich calculations when provided and are skipped cleanly when `nil`.

### U.S. State Sources (8)

| Source Key | Dataset | Auth | Link |
| :--- | :--- | :--- | :--- |
| `bea_rpp` | BEA Regional Price Parities (FRED) | Keyless | [FRED RPP](https://stlouisfed.org) |
| `fred_pcpi` | State Per Capita Personal Income (FRED) | Keyless | [FRED PCPI](https://stlouisfed.org) |
| `census_income` | U.S. Census ACS Median Household Income | Optional Free Key | [Census Signup](https://census.gov) |
| `gas_price` | GasBuddy (`ex_gasbuddy`) -> AAA (`gasrate`) | Keyless | [ExGasbuddy](https://github.com) |
| `eia_gas` | U.S. EIA Weekly Retail Gasoline | Optional Free Key | [EIA OpenData](https://eia.gov) |
| `gsa_lodging` | OpenGSA Per Diem Lodging Rates | Optional Free Key | [OpenGSA API](https://gsa.gov) |
| `hud_fmr` | HUD Fair Market Rents (2BR) | Optional Free Token | [HUD User API](https://huduser.gov) |

### International Country Sources (10)

| Source Key | Dataset | Auth | Link |
| :--- | :--- | :--- | :--- |
| `world_bank_ppp` | World Bank PPP Price Level Ratio | Keyless | [World Bank API](https://worldbank.org) |
| `world_bank_gas` | World Bank Retail Gasoline (USD/L vs US) | Keyless | [World Bank Gas](https://worldbank.org) |
| `world_bank_gdp_ppp` | World Bank GDP Per Capita, PPP | Keyless | [World Bank GDP](https://worldbank.org) |
| `steam_digital` | Digital / Steam Regional Price Parity | Keyless | [SteamTracking](https://github.com) |
| `big_mac` | The Economist Big Mac Index | Keyless | [Big Mac Data](https://github.com) |
| `oecd_pli` | OECD Comparative Price Levels | Keyless | [OECD SDMX](https://oecd.org) |
| `imf_ppp` | IMF WEO Implied PPP (`PPPEX`) | Keyless | [IMF DataMapper](https://imf.org) |
| `eurostat_pli` | Eurostat Comparative Price Levels | Keyless | [Eurostat API](https://europa.eu) |
| `numbeo_cpi` | Numbeo Country Consumer Price Index | Optional Paid Key | [Numbeo API](https://numbeo.com) |
| `global_petrol` | GlobalPetrolPrices Retail Gasoline | Optional Paid Key | [GlobalPetrolPrices](https://globalpetrolprices.com) |
## Configuration (`config/config.exs`)

Connect `:app_pricing` to your parent app's `Nebulex` cache (optional) and schedule `AppPricing.Workers.SyncWorker` in your parent app's `Oban` cron:

```elixir
config :app_pricing,
  nebulex_cache: MyApp.Cache,
  config_key: :regional_pricing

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

## Runtime Rules & Per-Source Weighting

Set your base rate, dampeners, floor price, optional API keys, custom weights (set any source weight to `0` to exclude it from scoring), and international country groupings via `Nebulex` or `AppPricing.Config.put/1`:

```elixir
MyApp.Cache.put(:regional_pricing, %{
  base_usd_price: 100.00,
  min_floor_price: 25.00,
  us_dampener: 0.75,           # 0.0 = flat base price, 1.0 = full raw index swing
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
```

## Usage

```elixir
# Trigger Oban sync (full or scoped)
%{} |> AppPricing.Workers.SyncWorker.new() |> Oban.insert()
%{"scope" => "us_only"} |> AppPricing.Workers.SyncWorker.new() |> Oban.insert()
%{"scope" => "intl_only"} |> AppPricing.Workers.SyncWorker.new() |> Oban.insert()

# Checkout lookups
{:ok, az} = AppPricing.get_us_state_price("AZ")
{:ok, latam} = AppPricing.get_intl_region_price("LATAM")
{:ok, brazil} = AppPricing.get_price_for_country("BRA")
AppPricing.dump_cache()
```

## Testing

```bash
mix deps.get
mix test
```
