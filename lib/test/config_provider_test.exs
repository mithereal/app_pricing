defmodule AppPricing.ConfigProviderTest do
  use ExUnit.Case, async: false

  import Mox

  alias AppPricing.Config
  alias AppPricing.Dataset.Behaviour
  alias AppPricing.MockDatasetProvider

  setup :verify_on_exit!

  setup do
    original_provider = Application.get_env(:app_pricing, :config_provider)
    original_defaults = Application.get_env(:app_pricing, :defaults)

    on_exit(fn ->
      restore_env(:config_provider, original_provider)
      restore_env(:defaults, original_defaults)
    end)

    :ok
  end

  defp restore_env(key, nil), do: Application.delete_env(:app_pricing, key)
  defp restore_env(key, val), do: Application.put_env(:app_pricing, key, val)

  describe "when :config_provider is not configured" do
    test "returns hardcoded defaults via Config.get/1 and Behaviour.fetch/1" do
      Application.delete_env(:app_pricing, :config_provider)

      assert Config.get(:us_conus_gsa_lodging) == 110.0
      assert Behaviour.fetch(:us_median_2br_rent) == 1_450.0
      assert Behaviour.fetch(:fallback_us_gas_price) == 3.45
    end
  end

  describe "when :config_provider is configured" do
    setup do
      Application.put_env(:app_pricing, :config_provider, MockDatasetProvider)
      :ok
    end

    test "uses provider value when present and normalizes integers to floats" do
      expect(MockDatasetProvider, :get, fn :us_conus_gsa_lodging -> 135 end)
      expect(MockDatasetProvider, :get, fn :fallback_us_gas_price -> 3.89 end)

      assert Behaviour.fetch(:us_conus_gsa_lodging) === 135.0
      assert Behaviour.fetch(:fallback_us_gas_price) === 3.89
    end

    test "falls back to defaults when provider returns nil" do
      expect(MockDatasetProvider, :get, fn :fallback_us_pcpi -> nil end)

      assert Behaviour.fetch(:fallback_us_pcpi) == 70_000.0
    end

    test "merges provider overrides into full Config.get/0 map" do
      expect(MockDatasetProvider, :get, 7, fn
        :us_conus_gsa_lodging -> 125.0
        :fallback_us_wb_gdp_ppp -> 90_000.0
        _other -> nil
      end)

      cfg = Config.get()

      assert cfg.us_conus_gsa_lodging == 125.0
      assert cfg.fallback_us_wb_gdp_ppp == 90_000.0
      assert cfg.us_median_2br_rent == 1_450.0
    end
  end
end
