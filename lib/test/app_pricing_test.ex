defmodule AppPricingTest do
  use ExUnit.Case, async: false
  import Mox
  alias AppPricing.Workers.SyncWorker
  alias ExGasbuddy.{SearchResult, Station}

  setup :verify_on_exit!

  setup do
    Application.delete_env(:app_pricing, :nebulex_cache)
    Application.delete_env(:app_pricing, :config_key)

    AppPricing.Config.put(%{
      base_usd_price: 100.00, min_floor_price: 30.00, us_dampener: 0.75, intl_dampener: 0.60,
      gsa_api_key: "gsa_k", hud_api_token: "hud_t", census_api_key: "cen_k",
      eia_api_key: "eia_k", numbeo_api_key: "num_k", global_petrol_api_key: "gp_k",
      intl_regions: %{"EU_WEST" => ["DEU"], "LATAM" => ["BRA"], "APAC" => ["JPN"]}
    })

    Req.Test.stub(AppPricingStub, fn conn ->
      path = conn.request_path
      cond do
        String.contains?(path, "fredgraph.csv") ->
          Plug.Conn.send_resp(conn, 200, "DATE,VAL\n2026-01-01,#{if String.contains?(conn.query_string, "USPCPI"), do: "70000", else: "105.0"}\n")
        String.contains?(path, "/acs/acs1") ->
          Req.Test.json(conn, [["NAME", "B19013_001E", "state"], ["Test", "78500", "04"]])
        String.contains?(path, "/petroleum/pri/gnd/") ->
          Req.Test.json(conn, %{"response" => %{"data" => [%{"value" => 3.50}]}})
        String.contains?(path, "/travel/perdiem/") ->
          Req.Test.json(conn, %{"rates" => [%{"rate" => [%{"months" => %{"month" => [%{"value" => 110}]}}]}]})
        String.contains?(path, "/hudapi/public/fmr/") ->
          Req.Test.json(conn, %{"data" => %{"counties" => [%{"Two-Bedroom" => 1450}]}})
        String.contains?(path, "big-mac-full-index.csv") ->
          Plug.Conn.send_resp(conn, 200, "date,iso_a3,currency_code,USD_raw,dollar_ex\n2026-01-01,DEU,EUR,-0.05,0.92\n2026-01-01,BRA,BRL,-0.15,5.00\n2026-01-01,JPN,JPY,-0.25,150.0\n")
        String.contains?(path, "://er-api.com") ->
          Req.Test.json(conn, %{"rates" => %{"USD" => 1.0, "EUR" => 0.92, "BRL" => 5.05, "JPY" => 150.0}})
        String.contains?(path, "AppPricingParity.json") ->
          Req.Test.json(conn, %{"DE" => 0.92, "BR" => 0.55, "JP" => 0.85})
        String.contains?(path, "/indicator/") ->
          val = cond do
            String.contains?(path, "PA.NUS.PPPC.RF") -> 0.85
            String.contains?(path, "EP.PMP.SGAS.CD") -> if(String.contains?(path, "/USA/"), do: 0.95, else: 1.90)
            true -> if(String.contains?(path, "/USA/"), do: 85_000.0, else: 68_000.0)
          end
          Req.Test.json(conn, [%{"page" => 1}, [%{"value" => val}]])
        String.contains?(path, "DSD_PPP@DF_PPP_CPL") ->
          Req.Test.json(conn, %{"data" => %{"dataSets" => [%{"series" => %{"0:0" => %{"observations" => %{"0" => [90.0]}}}}]}})
        String.contains?(path, "/datamapper/api/v1/PPPEX/") ->
          iso = List.last(String.split(path, "/"))
          Req.Test.json(conn, %{"values" => %{"PPPEX" => %{iso => %{"2026" => 0.75}}}})
        String.contains?(path, "prc_ppp_ind") ->
          Req.Test.json(conn, %{"value" => %{"0" => 105.0, "1" => 115.0}, "dimension" => %{"geo" => %{"category" => %{"index" => %{"DE" => 0, "US" => 1}}}}})
        String.contains?(path, "country_prices") ->
          Req.Test.json(conn, %{"cpi_index" => 88.0})
        String.contains?(path, "get_gasoline_prices") ->
          Req.Test.json(conn, %{"price_usd" => "1.85"})
      end
    end)
    :ok
  end

  test "scales plans with currency conversion, Money structs, and Stripe cents" do
    opts = [req_options: [plug: {Req.Test, AppPricingStub}]]
    assert :ok = AppPricing.sync_all_intl_regions(opts)

    # 1. Float plans + Stripe cents (2-decimal BRL vs zero-decimal JPY)
    br_cents = AppPricing.scale_plans(%{pro: 50.00}, %{country: "BR"}, format: :cents)
    assert br_cents.currency == "BRL"
    assert is_integer(br_cents.plans.pro) and br_cents.plans.pro > 0
    assert AppPricing.to_stripe_cents(68.99, "BRL") == 6899
    assert AppPricing.to_stripe_cents(2310.0, "JPY") == 2310

    # 2. Optional `%Money{}` struct support (when `:ex_money` is loaded)
    if Code.ensure_loaded?(Money) do
      money_plans = %{pro: apply(Money, :new, [:USD, "50.00"])}
      scaled = AppPricing.scale_plans(money_plans, %{country: "JP"})
      assert scaled.currency == "JPY"
      assert scaled.plans.pro.__struct__ == Money
      assert AppPricing.to_stripe_cents(scaled.plans.pro) == Decimal.to_integer(scaled.plans.pro.amount)
    end
  end

  test "syncs US states, global sources, weights, and Oban worker" do
    now = DateTime.utc_now() |> DateTime.to_iso8601()
    station = %Station{id: "1", prices: %{regular: %{cash: %{price: 3.10, posted_time: now}}}}
    expect(ExGasbuddy.MockClient, :search, fn "85004", _ -> {:ok, %SearchResult{stations: [station]}} end)

    opts = [states: ["AZ"], req_options: [plug: {Req.Test, AppPricingStub}], gasrate_fn: fn "US" -> 3.50; _ -> nil end]
    assert :ok = AppPricing.sync_all_us_states(opts)
    assert {:ok, az} = AppPricing.get_us_state_price("AZ")
    assert map_size(az.sources) == 7
    assert AppPricing.weighted_average(%{a: 2.0, b: 1.0}, %{a: 3.0, b: 1.0}) == 1.75
    assert :ok = SyncWorker.perform(%Oban.Job{args: %{"scope" => "intl_only"}})
  end
end
