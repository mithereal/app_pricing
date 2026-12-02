defmodule AppPricing.Datasets do
  alias ExGasbuddy.Station
  NimbleCSV.define(CSVParser, separator: ",", escape: "\"")

  @fred_csv_base "https://stlouisfed.org"
  @gsa_api_base "https://gsa.gov"
  @hud_api_base "https://huduser.gov"
  @big_mac_csv_url "https://githubusercontent.com"
  @world_bank_api_base "https://worldbank.org"
  @oecd_sdmx_base "https://oecd.org"

  @us_conus_gsa_lodging 110.0
  @us_median_2br_rent 1_450.0
  @fallback_us_gas_price 3.45

  @state_anchor_zips %{
    "AL" => "35203", "AK" => "99501", "AZ" => "85004", "AR" => "72201", "CA" => "90012",
    "CO" => "80202", "CT" => "06103", "DE" => "19801", "FL" => "32801", "GA" => "30303",
    "HI" => "96813", "ID" => "83702", "IL" => "60601", "IN" => "46204", "IA" => "50309",
    "KS" => "67202", "KY" => "40202", "LA" => "70112", "ME" => "04101", "MD" => "21201",
    "MA" => "02108", "MI" => "48226", "MN" => "55401", "MS" => "39201", "MO" => "63101",
    "MT" => "59101", "NE" => "68102", "NV" => "89101", "NH" => "03101", "NJ" => "07102",
    "NM" => "87102", "NY" => "10001", "NC" => "28202", "ND" => "58102", "OH" => "43215",
    "OK" => "73102", "OR" => "97204", "PA" => "19102", "RI" => "02903", "SC" => "29201",
    "SD" => "57104", "TN" => "37201", "TX" => "75201", "UT" => "84101", "VT" => "05401",
    "VA" => "23219", "WA" => "98101", "WV" => "25301", "WI" => "53202", "WY" => "82001"
  }

  def fetch_us_state_sources(state_abbr, config, us_avg_gas \\ nil, opts \\ []) do
    state = String.upcase(state_abbr)
    national_gas = us_avg_gas || fetch_national_avg_gas(opts)
    {gas_mult, gas_provider} = fetch_state_gas_multiplier(state, national_gas, opts)

    sources =
      %{
        bea_rpp: fetch_fred_state_rpp(state, opts),
        gas_price: gas_mult,
        gsa_lodging: fetch_gsa_state_avg(state, config[:gsa_api_key], opts),
        hud_fmr: fetch_hud_state_fmr(state, config[:hud_api_token], opts)
      }
      |> Enum.reject(fn {_k, v} -> is_nil(v) end)
      |> Map.new()

    {sources, %{gas_provider: gas_provider, national_gas_baseline: national_gas}}
  end

  def fetch_national_avg_gas(opts \\ []) do
    case fetch_gasrate_price("US", opts) do
      price when is_number(price) and price > 0 -> price
      _ ->
        samples = ["10001", "60601", "90012"] |> Enum.map(&fetch_gasbuddy_zip_avg/1) |> Enum.reject(&is_nil/1)
        if length(samples) > 0, do: Float.round(Enum.sum(samples) / length(samples), 3), else: @fallback_us_gas_price
    end
  end

  def fetch_state_gas_multiplier(state_abbr, national_avg_gas \\ @fallback_us_gas_price, opts \\ []) do
    state = String.upcase(state_abbr)
    case fetch_gasbuddy_state_avg(state) do
      price when is_number(price) and price > 0 -> {Float.round(price / national_avg_gas, 4), :ex_gasbuddy}
      _ ->
        case fetch_gasrate_price(state, opts) do
          price when is_number(price) and price > 0 -> {Float.round(price / national_avg_gas, 4), :gasrate}
          _ -> {nil, :unavailable}
        end
    end
  end
  # Continuation of lib/app_pricing/datasets.ex
  defp fetch_gasbuddy_state_avg(state), do: Map.get(@state_anchor_zips, state) |> then(&(&1 && fetch_gasbuddy_zip_avg(&1)))

  defp fetch_gasbuddy_zip_avg(zip) do
    with {:ok, %{stations: stations}} <- ExGasbuddy.search(zip, limit: 15, fuel: "regular_gas"),
         fresh <- Station.filter_fresh(stations, :regular, 48),
         prices <- Enum.map(fresh, &Station.best_price(&1, :regular)) |> Enum.reject(&is_nil/1),
         true <- length(prices) > 0 do
      Float.round(Enum.sum(prices) / length(prices), 3)
    else
      _ -> nil
    end
  end

  defp fetch_gasrate_price(region_code, opts) do
    if custom_fn = Keyword.get(opts, :gasrate_fn), do: custom_fn.(region_code), else: call_gasrate_lib(region_code)
  end

  defp call_gasrate_lib(code) do
    res = if function_exported?(Gasrate, :fetch_rates, 1), do: apply(Gasrate, :fetch_rates, [code]), else: nil
    case res do
      {:ok, %{regular: p}} when is_number(p) and p > 0 -> p
      %{regular: p} when is_number(p) and p > 0 -> p
      _ -> nil
    end
  rescue
    _ -> nil
  end

  def fetch_fred_state_rpp(state, opts \\ []) do
    with {:ok, %{status: 200, body: body}} <- http_get("#{@fred_csv_base}?id=#{state}RPP", opts),
         [_headers | rows] <- CSVParser.parse_string(body, skip_headers: false),
         [_date, val_str] <- List.last(rows),
         val when val > 0 <- parse_float(val_str),
         do: Float.round(val / 100.0, 4), else: (_ -> nil)
  end

  def fetch_gsa_state_avg(_state, nil, _opts), do: nil
  def fetch_gsa_state_avg(state, api_key, opts) do
    url = "#{@gsa_api_base}/#{state}/year/#{Date.utc_today().year}"
    with {:ok, %{status: 200, body: %{"rates" => [%{"rate" => rates} | _]}}} <- http_get(url, opts, headers: [{"x-api-key", api_key}]),
         months <- Enum.flat_map(rates, &(get_in(&1, ["months", "month"]) || [])),
         true <- length(months) > 0,
         avg <- Enum.sum(Enum.map(months, &(&1["value"] || 0))) / length(months),
         true <- avg > 0, do: Float.round(avg / @us_conus_gsa_lodging, 4), else: (_ -> nil)
  end

  def fetch_hud_state_fmr(_state, nil, _opts), do: nil
  def fetch_hud_state_fmr(state, token, opts) do
    with {:ok, %{status: 200, body: %{"data" => %{"counties" => counties}}}} <- http_get("#{@hud_api_base}/#{state}", opts, headers: [{"Authorization", "Bearer #{token}"}]),
         rents <- Enum.map(counties, &(&1["Two-Bedroom"] || 0)) |> Enum.filter(&(&1 > 0)),
         true <- length(rents) > 0, do: Float.round(Enum.sum(rents) / length(rents) / @us_median_2br_rent, 4), else: (_ -> nil)
  end

  def fetch_big_mac_index(opts \\ []) do
    with {:ok, %{status: 200, body: body}} <- http_get(@big_mac_csv_url, opts),
         [headers | rows] <- CSVParser.parse_string(body, skip_headers: false) do
      [i_iso, i_date, i_raw] = Enum.map(["iso_a3", "date", "USD_raw"], fn h -> Enum.find_index(headers, &(&1 == h)) end)
      rows |> Enum.group_by(&Enum.at(&1, i_iso)) |> Map.new(fn {iso, r} ->
        latest = Enum.max_by(r, &Enum.at(&1, i_date))
        {iso, Float.round(1.0 + parse_float(Enum.at(latest, i_raw)), 4)}
      end)
    else
      _ -> %{}
    end
  end

  def fetch_country_sources(iso, big_mac_map, opts \\ []) do
    %{big_mac: Map.get(big_mac_map, iso), world_bank_ppp: fetch_wb_ppp(iso, opts), oecd_pli: fetch_oecd_pli(iso, opts)}

    |> Enum.reject(fn {_k, v} -> is_nil(v) end) |> Map.new()
  end

  defp fetch_wb_ppp(iso, opts) do
    with {:ok, %{status: 200, body: [_, [%{"value" => val} | _]]}} <- http_get("#{@world_bank_api_base}/#{iso}/indicator/PA.NUS.PPPC.RF?format=json&mrv=1", opts),
         true <- is_number(val) and val > 0, do: Float.round(val, 4), else: (_ -> nil)
  end

  defp fetch_oecd_pli(iso, opts) do
    with {:ok, %{status: 200, body: %{"data" => %{"dataSets" => [%{"series" => s} | _]}}}} <- http_get("#{@oecd_sdmx_base}/#{iso}.A.CPL...USA?lastNObservations=1&format=jsondata", opts),
         val when is_number(val) <- s |> Map.values() |> List.first() |> get_in(["observations"]) |> Map.values() |> List.first() |> List.first(),
         do: Float.round(val / 100.0, 4), else: (_ -> nil)
  end

  defp http_get(url, opts, extra \\ []), do: Req.get(url, Keyword.merge(Keyword.get(opts, :req_options, []), extra))
  defp parse_float(val) when is_binary(val), do: (case Float.parse(val) do {n, _} -> n; :error -> 0.0 end)
  defp parse_float(val) when is_number(val), do: val * 1.0
  defp parse_float(_), do: 0.0
end