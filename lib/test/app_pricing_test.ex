defmodule AppPricingTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: nil, prefix: "public"

  import Mox

  alias AppPricing.Workers.SyncWorker
  alias ExGasbuddy.{SearchResult, Station}

  setup :verify_on_exit!

  setup do
    Application.delete_env(:app_pricing, :nebulex_cache)
    Application.delete_env(:app_pricing, :config_key)

    AppPricing.Config.put(%{
      base_usd_price: 100.00,
      min_floor_price: 30.00,
      us_dampener: 0.75,
      intl_dampener: 0.60,
      gsa_api_key: "test_gsa_key",
      hud_api_token: "test_hud_token",
      intl_regions: %{
        "LATAM" => ["BRA", "MEX"],
        "APAC" => ["JPN"]
      }
    })

    Req.Test.stub(AppPricingDatasetsStub, fn conn ->
      cond do
        String.contains?(conn.request_path, "fredgraph.csv") ->
          body =
            case conn.query_string do
              "id=AZRPP" -> "DATE,AZRPP\n2026-01-01,98.0\n"
              "id=CARPP" -> "DATE,CARPP\n2026-01-01,114.0\n"
              _ -> "DATE,RPP\n2026-01-01,100.0\n"
            end

          Plug.Conn.send_resp(conn, 200, body)

        String.contains?(conn.request_path, "/travel/perdiem/") ->
          Req.Test.json(conn, %{
            "rates" => [%{"rate" => [%{"months" => %{"month" => [%{"value" => 110}]}}]}]
          })

        String.contains?(conn.request_path, "/hudapi/public/fmr/") ->
          Req.Test.json(conn, %{"data" => %{"counties" => [%{"Two-Bedroom" => 1450}]}})

        String.contains?(conn.request_path, "big-mac-full-index.csv") ->
          csv = """
          date,iso_a3,USD_raw
          2026-01-01,BRA,-0.15
          2026-01-01,MEX,-0.10
          2026-01-01,JPN,-0.40
          """

          Plug.Conn.send_resp(conn, 200, csv)

        String.contains?(conn.request_path, "/indicator/PA.NUS.PPPC.RF") ->
          Req.Test.json(conn, [%{"page" => 1}, [%{"value" => 0.65}]])

        String.contains?(conn.request_path, "DSD_PPP@DF_PPP_CPL") ->
          Req.Test.json(conn, %{
            "data" => %{
              "dataSets" => [
                %{"series" => %{"0:0" => %{"observations" => %{"0" => [70.0]}}}}
              ]
            }
          })

        true ->
          Plug.Conn.send_resp(conn, 404, "Not Found")
      end
    end)

    :ok
  end

  test "uses parent app Nebulex cache directly when configured" do
    defmodule ParentNebulexCache do
      def start_link, do: Agent.start_link(fn -> %{} end, name: __MODULE__)
      def get(key), do: Agent.get(__MODULE__, &Map.get(&1, key))
      def put(key, val), do: Agent.update(__MODULE__, &Map.put(&1, key, val))
      def all, do: Agent.get(__MODULE__, &Map.keys(&1))
    end

    {:ok, _} = ParentNebulexCache.start_link()
    ParentNebulexCache.put(:regional_pricing, %{base_usd_price: 200.00, intl_regions: %{"APAC" => ["JPN"]}})

    Application.put_env(:app_pricing, :nebulex_cache, ParentNebulexCache)

    opts = [req_options: [plug: {Req.Test, AppPricingDatasetsStub}]]
    assert :ok = AppPricing.sync_all_intl_regions(opts)

    assert {:ok, apac} = AppPricing.get_intl_region_price("APAC")
    assert apac.base_usd_price == 200.00
    assert {:app_pricing_data, {:intl_region, "APAC"}} in ParentNebulexCache.all()
  end

  test "falls back to built-in ETS when no parent Nebulex cache is configured" do
    now = DateTime.utc_now() |> DateTime.to_iso8601()

    fresh_station = %Station{
      id: "1",
      name: "Circle K",
      prices: %{
        regular: %{
          cash: %{price: 3.10, posted_time: now},
          credit: %{price: 3.20, posted_time: now}
        }
      }
    }

    expect(ExGasbuddy.MockClient, :search, fn "85004", _opts ->
      {:ok, %SearchResult{stations: [fresh_station], total_count: 1}}
    end)

    expect(ExGasbuddy.MockClient, :search, fn "90012", _opts ->
      {:error, :csrf_blocked}
    end)

    opts = [
      states: ["AZ", "CA"],
      req_options: [plug: {Req.Test, AppPricingDatasetsStub}],
      gasrate_fn: fn
        "US" -> 3.50
        "CA" -> 4.90
        _ -> nil
      end
    ]

    assert :ok = AppPricing.sync_all_us_states(opts)
    assert {:ok, %{source_meta: %{gas_provider: :ex_gasbuddy}}} = AppPricing.get_us_state_price("AZ")
    assert {:ok, %{source_meta: %{gas_provider: :gasrate}}} = AppPricing.get_us_state_price("CA")

    stub(ExGasbuddy.MockClient, :search, fn _zip, _opts -> {:error, :offline} end)
    assert :ok = perform_job(SyncWorker, %{"scope" => "intl_only"})
  end
end
