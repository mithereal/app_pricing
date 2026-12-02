import Config

config :app_pricing, :defaults, %{
  base_usd_price: 100.00,
  min_floor_price: 25.00,
  us_dampener: 0.75,           # 0.0 = flat national price, 1.0 = full raw index swing
  intl_dampener: 0.65,

  # Optional API keys (all 13 keyless sources + FX rates still run if these are nil)
  gsa_api_key: System.get_env("GSA_API_KEY"),
  hud_api_token: System.get_env("HUD_API_TOKEN"),
  census_api_key: System.get_env("CENSUS_API_KEY"),
  eia_api_key: System.get_env("EIA_API_KEY"),
  numbeo_api_key: System.get_env("NUMBEO_API_KEY"),
  global_petrol_api_key: System.get_env("GLOBAL_PETROL_API_KEY"),

  # Relative weights per source (set any key to 0 to exclude from scoring)
  us_weights: %{
    bea_rpp: 3.0,
    fred_pcpi: 2.0,
    census_income: 2.0,
    hud_fmr: 1.5,
    gsa_lodging: 1.5,
    gas_price: 1.0,
    eia_gas: 1.0
  },
  intl_weights: %{
    world_bank_ppp: 3.0,
    steam_digital: 2.5,
    oecd_pli: 2.0,
    eurostat_pli: 2.0,
    imf_ppp: 2.0,
    world_bank_gdp_ppp: 1.5,
    numbeo_cpi: 1.5,
    big_mac: 1.0,
    world_bank_gas: 0.75,
    global_petrol: 0.75
  },

  # Custom international areas (3-letter ISO-3 country codes)
  intl_regions: %{
    "EU_WEST" => ["DEU", "FRA", "NLD", "ESP", "ITA", "GBR"],
    "LATAM"   => ["BRA", "MEX", "COL", "ARG", "CHL"],
    "APAC"    => ["JPN", "KOR", "AUS", "SGP", "IND"]
  }
}
