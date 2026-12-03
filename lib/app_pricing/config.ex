defmodule AppPricing.Config do
  @default_key :regional_pricing

  @defaults %{
    base_usd_price: 100.00,
    min_floor_price: 25.00,
    us_dampener: 0.75,
    intl_dampener: 0.65,
    gsa_api_key: nil,
    hud_api_token: nil,
    census_api_key: nil,
    eia_api_key: nil,
    numbeo_api_key: nil,
    global_petrol_api_key: nil,
    # Per-source relative weights for U.S. states (auto-normalized for available sources)
    us_weights: %{
      # Broad regional price parity (highest signal)
      bea_rpp: 3.0,
      # Per capita personal income
      fred_pcpi: 2.0,
      # Median household income
      census_income: 2.0,
      # Housing / rent proxy
      hud_fmr: 1.5,
      # Travel / hospitality baseline
      gsa_lodging: 1.5,
      # Real-time local pump price (ExGasbuddy / GasolinePrice)
      gas_price: 1.0,
      # Official EIA weekly fuel average
      eia_gas: 1.0
    },
    # Per-source relative weights for international countries
    intl_weights: %{
      # Broad macro PPP ratio
      world_bank_ppp: 3.0,
      # Digital/software willingness-to-pay parity
      steam_digital: 2.5,
      # Comparative price levels
      oecd_pli: 2.0,
      # European comparative price levels
      eurostat_pli: 2.0,
      # IMF WEO implied PPP ratio
      imf_ppp: 2.0,
      # Income / spending capacity
      world_bank_gdp_ppp: 1.5,
      # Local consumer price index
      numbeo_cpi: 1.5,
      # Informal consumer benchmark
      big_mac: 1.0,
      # Global fuel price parity
      world_bank_gas: 0.75,
      # Real-time international pump price
      global_petrol: 0.75
    },
    intl_regions: %{
      "EU_WEST" => ["DEU", "FRA", "NLD", "ESP", "ITA", "GBR"],
      "LATAM" => ["BRA", "MEX", "COL", "ARG", "CHL"],
      "APAC" => ["JPN", "KOR", "AUS", "SGP", "IND"]
    }
  }

  def get do
    user_cfg = fetch_from_nebulex() || Application.get_env(:app_pricing, :defaults, %{})
    merged = Map.merge(@defaults, user_cfg)

    # Deep-merge custom weight overrides so partial weight maps preserve remaining defaults
    %{
      merged
      | us_weights: Map.merge(@defaults.us_weights, Map.get(user_cfg, :us_weights, %{})),
        intl_weights: Map.merge(@defaults.intl_weights, Map.get(user_cfg, :intl_weights, %{}))
    }
  end

  def put(config_map) when is_map(config_map) do
    merged = Map.merge(get(), config_map)

    case put_to_nebulex(merged) do
      :ok -> :ok
      :not_configured -> Application.put_env(:app_pricing, :defaults, merged)
    end
  end

  defp fetch_from_nebulex do
    cache_mod = Application.get_env(:app_pricing, :nebulex_cache)
    key = Application.get_env(:app_pricing, :config_key, @default_key)

    if Code.ensure_loaded?(Nebulex) and is_atom(cache_mod) and
         function_exported?(cache_mod, :get, 1),
       do:
         (try do
            apply(cache_mod, :get, [key])
          catch
            :exit, _ -> nil
          end)
  end

  defp put_to_nebulex(value) do
    cache_mod = Application.get_env(:app_pricing, :nebulex_cache)
    key = Application.get_env(:app_pricing, :config_key, @default_key)

    if Code.ensure_loaded?(Nebulex) and is_atom(cache_mod) and
         function_exported?(cache_mod, :put, 2),
       do:
         (
           apply(cache_mod, :put, [key, value])
           :ok
         ),
       else: :not_configured
  end
end
