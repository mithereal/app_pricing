defmodule AppPricing.Config do
  @moduledoc """
  Resolves regional pricing configuration from the parent app's optional Nebulex
  cache module or Application environment, merged with safe defaults.
  """

  @default_key :regional_pricing

  @defaults %{
    base_usd_price: 100.00,
    min_floor_price: 25.00,
    us_dampener: 0.75,
    intl_dampener: 0.65,
    gsa_api_key: nil,
    hud_api_token: nil,
    intl_regions: %{
      "EU_WEST" => ["DEU", "FRA", "NLD", "ESP", "ITA", "GBR"],
      "LATAM"   => ["BRA", "MEX", "COL", "ARG", "CHL"],
      "APAC"    => ["JPN", "KOR", "AUS", "SGP", "IND"]
    }
  }

  def get do
    user_cfg =
      fetch_from_nebulex() ||
        Application.get_env(:app_pricing, :defaults, %{})

    Map.merge(@defaults, user_cfg)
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

    if Code.ensure_loaded?(Nebulex) and is_atom(cache_mod) and function_exported?(cache_mod, :get, 1) do
      try do
        apply(cache_mod, :get, [key])
      catch
        :exit, _ -> nil
      end
    end
  end

  defp put_to_nebulex(value) do
    cache_mod = Application.get_env(:app_pricing, :nebulex_cache)
    key = Application.get_env(:app_pricing, :config_key, @default_key)

    if Code.ensure_loaded?(Nebulex) and is_atom(cache_mod) and function_exported?(cache_mod, :put, 2) do
      apply(cache_mod, :put, [key, value])
      :ok
    else
      :not_configured
    end
  end
end
