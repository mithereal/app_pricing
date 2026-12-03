defmodule AppPricing.Datasets do
  alias ExGasbuddy.Station
  alias AppPricing.Config

  NimbleCSV.define(CSVParser, separator: ",", escape: "\"")


  # U.S. Dataset URLs
  @fred_csv_base "https://stlouisfed.org"
  @census_acs_base "https://census.gov"
  @gsa_api_base "https://gsa.gov"
  @hud_api_base "https://huduser.gov"
  @eia_api_base "https://eia.gov"

  # International Dataset URLs
  @big_mac_csv_url "https://githubusercontent.com"
  @world_bank_api_base "https://worldbank.org"
  @oecd_sdmx_base "https://oecd.org"
  @imf_weo_base "https://imf.org"
  @eurostat_api_base "https://europa.eu"
  @steam_ppp_url "https://githubusercontent.com"
  @numbeo_api_base "https://numbeo.com"
  @global_petrol_base "https://globalpetrolprices.com"


defp us_conus_gsa_lodging, do: Config.get(:us_conus_gsa_lodging)
defp us_median_2br_rent, do: Config.get(:us_median_2br_rent)
defp fallback_us_gas_price, do: Config.get(:fallback_us_gas_price)
defp fallback_us_pcpi, do: Config.get(:fallback_us_pcpi)
defp fallback_us_census_income, do: Config.get(:fallback_us_census_income)
defp fallback_us_wb_gas_liter, do: Config.get(:fallback_us_wb_gas_liter)
defp fallback_us_wb_gdp_ppp, do: Config.get(:fallback_us_wb_gdp_ppp)

  @state_fips %{
    "AL" => "01",
    "AK" => "02",
    "AZ" => "04",
    "AR" => "05",
    "CA" => "06",
    "CO" => "08",
    "CT" => "09",
    "DE" => "10",
    "FL" => "12",
    "GA" => "13",
    "HI" => "15",
    "ID" => "16",
    "IL" => "17",
    "IN" => "18",
    "IA" => "19",
    "KS" => "20",
    "KY" => "21",
    "LA" => "22",
    "ME" => "23",
    "MD" => "24",
    "MA" => "25",
    "MI" => "26",
    "MN" => "27",
    "MS" => "28",
    "MO" => "29",
    "MT" => "30",
    "NE" => "31",
    "NV" => "32",
    "NH" => "33",
    "NJ" => "34",
    "NM" => "35",
    "NY" => "36",
    "NC" => "37",
    "ND" => "38",
    "OH" => "39",
    "OK" => "40",
    "OR" => "41",
    "PA" => "42",
    "RI" => "44",
    "SC" => "45",
    "SD" => "46",
    "TN" => "47",
    "TX" => "48",
    "UT" => "49",
    "VT" => "50",
    "VA" => "51",
    "WA" => "53",
    "WV" => "54",
    "WI" => "55",
    "WY" => "56"
  }

  @state_anchor_zips %{
    "AL" => "35203",
    "AK" => "99501",
    "AZ" => "85004",
    "AR" => "72201",
    "CA" => "90012",
    "CO" => "80202",
    "CT" => "06103",
    "DE" => "19801",
    "FL" => "32801",
    "GA" => "30303",
    "HI" => "96813",
    "ID" => "83702",
    "IL" => "60601",
    "IN" => "46204",
    "IA" => "50309",
    "KS" => "67202",
    "KY" => "40202",
    "LA" => "70112",
    "ME" => "04101",
    "MD" => "21201",
    "MA" => "02108",
    "MI" => "48226",
    "MN" => "55401",
    "MS" => "39201",
    "MO" => "63101",
    "MT" => "59101",
    "NE" => "68102",
    "NV" => "89101",
    "NH" => "03101",
    "NJ" => "07102",
    "NM" => "87102",
    "NY" => "10001",
    "NC" => "28202",
    "ND" => "58102",
    "OH" => "43215",
    "OK" => "73102",
    "OR" => "97204",
    "PA" => "19102",
    "RI" => "02903",
    "SC" => "29201",
    "SD" => "57104",
    "TN" => "37201",
    "TX" => "75201",
    "UT" => "84101",
    "VT" => "05401",
    "VA" => "23219",
    "WA" => "98101",
    "WV" => "25301",
    "WI" => "53202",
    "WY" => "82001"
  }

  def fetch_us_baselines(config, opts \\ []) do
    %{
      us_gas: fetch_national_avg_gas(opts),
      us_pcpi: fetch_fred_raw("USPCPI", opts) || fallback_us_pcpi(),
      us_census_income:
        fetch_census_income_raw("us:*", config[:census_api_key], opts) ||
          fallback_us_census_income()
    }
  end

  def fetch_us_state_sources(state_abbr, config, us_base \\ %{}, opts \\ []) do
    state = String.upcase(state_abbr)
    nat_gas = Map.get(us_base, :us_gas, fallback_us_gas_price())
    {gas_mult, gas_provider} = fetch_state_gas_multiplier(state, nat_gas, opts)

    sources =
      %{
        bea_rpp: fetch_fred_state_rpp(state, opts),
        fred_pcpi:
          fetch_fred_state_pcpi(state, Map.get(us_base, :us_pcpi, fallback_us_pcpi()), opts),
        census_income:
          fetch_census_state_income(
            state,
            Map.get(us_base, :us_census_income, fallback_us_census_income()),
            config[:census_api_key],
            opts
          ),
        gas_price: gas_mult,
        eia_gas: fetch_eia_state_gas(state, nat_gas, config[:eia_api_key], opts),
        gsa_lodging: fetch_gsa_state_avg(state, config[:gsa_api_key], opts),
        hud_fmr: fetch_hud_state_fmr(state, config[:hud_api_token], opts)
      }
      |> Enum.reject(fn {_k, v} -> is_nil(v) end)
      |> Map.new()

    {sources, %{gas_provider: gas_provider, national_gas_baseline: nat_gas}}
  end

  def fetch_national_avg_gas(opts \\ []) do
    case fetch_gasrate_price("US", opts) do
      p when is_number(p) and p > 0 ->
        p

      _ ->
        samples =
          ["10001", "60601", "90012"]
          |> Enum.map(&fetch_gasbuddy_zip_avg/1)
          |> Enum.reject(&is_nil/1)

        if length(samples) > 0,
          do: Float.round(Enum.sum(samples) / length(samples), 3),
          else: fallback_us_gas_price()
    end
  end

  def fetch_state_gas_multiplier(state, nat_gas \\ fallback_us_gas_price(), opts \\ []) do
    case fetch_gasbuddy_state_avg(state) do
      p when is_number(p) and p > 0 ->
        {Float.round(p / nat_gas, 4), :ex_gasbuddy}

      _ ->
        case fetch_gasrate_price(state, opts) do
          p when is_number(p) and p > 0 -> {Float.round(p / nat_gas, 4), :gasrate}
          _ -> {nil, :unavailable}
        end
    end
  end

  defp fetch_gasbuddy_state_avg(state),
    do: Map.get(@state_anchor_zips, state) |> then(&(&1 && fetch_gasbuddy_zip_avg(&1)))

  defp fetch_gasbuddy_zip_avg(zip) do
    with {:ok, %{stations: stations}} <- ExGasbuddy.search(zip, limit: 15, fuel: "regular_gas"),
         fresh <- Station.filter_fresh(stations, :regular, 48),
         prices <- Enum.map(fresh, &Station.best_price(&1, :regular)) |> Enum.reject(&is_nil/1),
         true <- length(prices) > 0,
         do: Float.round(Enum.sum(prices) / length(prices), 3),
         else: (_ -> nil)
  end

  defp fetch_gasrate_price(code, opts),
    do: if(f = Keyword.get(opts, :gasrate_fn), do: f.(code), else: call_gasrate_lib(code))

  defp call_gasrate_lib(code) do
    res =
      if function_exported?(GasolinePrice, :fetch_rates, 1),
        do: apply(GasolinePrice, :fetch_rates, [code]),
        else: nil

    case res do
      {:ok, %{regular: p}} when is_number(p) and p > 0 -> p
      %{regular: p} when is_number(p) and p > 0 -> p
      _ -> nil
    end
  rescue
    _ -> nil
  end

  def fetch_fred_state_rpp(state, opts \\ []),
    do:
      with(
        v when is_number(v) and v > 0 <- fetch_fred_raw("#{state}RPP", opts),
        do: Float.round(v / 100.0, 4),
        else: (_ -> nil)
      )

  def fetch_fred_state_pcpi(state, us_pcpi, opts \\ []),
    do:
      with(
        v when is_number(v) and v > 0 <- fetch_fred_raw("#{state}PCPI", opts),
        do: Float.round(v / us_pcpi, 4),
        else: (_ -> nil)
      )

  defp fetch_fred_raw(series_id, opts) do
    with {:ok, %{status: 200, body: body}} <- http_get("#{@fred_csv_base}?id=#{series_id}", opts),
         [_h | rows] <- CSVParser.parse_string(body, skip_headers: false),
         [_, val] <- List.last(rows),
         v when v > 0 <- parse_float(val),
         do: v,
         else: (_ -> nil)
  end

  def fetch_census_state_income(state, us_income, key, opts \\ []) do
    with fips when not is_nil(fips) <- Map.get(@state_fips, state),
         v when is_number(v) and v > 0 <- fetch_census_income_raw("state:#{fips}", key, opts),
         do: Float.round(v / us_income, 4),
         else: (_ -> nil)
  end

  defp fetch_census_income_raw(geo_filter, key, opts) do
    key_param = if key, do: "&key=#{key}", else: ""
    url = "#{@census_acs_base}?get=NAME,B19013_001E&for=#{geo_filter}#{key_param}"

    with {:ok, %{status: 200, body: [_headers, [_name, val_str | _] | _]}} <- http_get(url, opts),
         v when v > 0 <- parse_float(val_str),
         do: v,
         else: (_ -> nil)
  end

  def fetch_eia_state_gas(_state, _nat_gas, nil, _opts), do: nil

  def fetch_eia_state_gas(state, nat_gas, api_key, opts) do
    url =
      "#{@eia_api_base}?api_key=#{api_key}&frequency=weekly&data[0]=value&facets[duoarea][]=S#{state}&facets[product][]=EPM0&sort[0][column]=period&sort[0][direction]=desc&length=1"

    with {:ok, %{status: 200, body: %{"response" => %{"data" => [%{"value" => val} | _]}}}} <-
           http_get(url, opts),
         p when p > 0 <- parse_float(val),
         do: Float.round(p / nat_gas, 4),
         else: (_ -> nil)
  end

  def fetch_gsa_state_avg(_state, nil, _opts), do: nil

  def fetch_gsa_state_avg(state, key, opts) do
    with {:ok, %{status: 200, body: %{"rates" => [%{"rate" => rates} | _]}}} <-
           http_get("#{@gsa_api_base}/#{state}/year/#{Date.utc_today().year}", opts,
             headers: [{"x-api-key", key}]
           ),
         months <- Enum.flat_map(rates, &(get_in(&1, ["months", "month"]) || [])),
         true <- length(months) > 0,
         avg <- Enum.sum(Enum.map(months, &(&1["value"] || 0))) / length(months),
         true <- avg > 0,
         do: Float.round(avg / us_conus_gsa_lodging(), 4),
         else: (_ -> nil)
  end

  def fetch_hud_state_fmr(_state, nil, _opts), do: nil

  def fetch_hud_state_fmr(state, token, opts) do
    with {:ok, %{status: 200, body: %{"data" => %{"counties" => counties}}}} <-
           http_get("#{@hud_api_base}/#{state}", opts,
             headers: [{"Authorization", "Bearer #{token}"}]
           ),
         rents <- Enum.map(counties, &(&1["Two-Bedroom"] || 0)) |> Enum.filter(&(&1 > 0)),
         true <- length(rents) > 0,
         do: Float.round(Enum.sum(rents) / length(rents) / us_median_2br_rent(), 4),
         else: (_ -> nil)
  end

  @iso3_to_iso2 %{
    "AUT" => "AT",
    "BEL" => "BE",
    "BGR" => "BG",
    "HRV" => "HR",
    "CYP" => "CY",
    "CZE" => "CZ",
    "DNK" => "DK",
    "EST" => "EE",
    "FIN" => "FI",
    "FRA" => "FR",
    "DEU" => "DE",
    "GRC" => "GR",
    "HUN" => "HU",
    "IRL" => "IE",
    "ITA" => "IT",
    "LVA" => "LV",
    "LTU" => "LT",
    "LUX" => "LU",
    "MLT" => "MT",
    "NLD" => "NL",
    "POL" => "PL",
    "PRT" => "PT",
    "ROU" => "RO",
    "SVK" => "SK",
    "SVN" => "SI",
    "ESP" => "ES",
    "SWE" => "SE",
    "GBR" => "GB",
    "NOR" => "NO",
    "CHE" => "CH",
    "ISL" => "IS",
    "TUR" => "TR",
    "BRA" => "BR",
    "MEX" => "MX",
    "COL" => "CO",
    "ARG" => "AR",
    "CHL" => "CL",
    "JPN" => "JP",
    "KOR" => "KR",
    "AUS" => "AU",
    "SGP" => "SG",
    "IND" => "IN"
  }

  def fetch_big_mac_index(opts \\ []) do
    with {:ok, %{status: 200, body: body}} <- http_get(@big_mac_csv_url, opts),
         [headers | rows] <- CSVParser.parse_string(body, skip_headers: false) do
      [i_iso, i_date, i_raw, i_ex] =
        Enum.map(["iso_a3", "date", "USD_raw", "dollar_ex"], fn h ->
          Enum.find_index(headers, &(&1 == h))
        end)

      rows
      |> Enum.group_by(&Enum.at(&1, i_iso))
      |> Map.new(fn {iso, r} ->
        latest = Enum.max_by(r, &Enum.at(&1, i_date))
        ex = if i_ex, do: parse_float(Enum.at(latest, i_ex)), else: 0.0

        {iso,
         %{multiplier: Float.round(1.0 + parse_float(Enum.at(latest, i_raw)), 4), dollar_ex: ex}}
      end)
    else
      _ -> %{}
    end
  end

  def fetch_steam_digital_parity(opts \\ []) do
    case http_get(@steam_ppp_url, opts) do
      {:ok, %{status: 200, body: %{} = map}} ->
        Map.new(map, fn {k, v} -> {String.upcase(k), parse_float(v)} end)

      _ ->
        %{}
    end
  end

  def fetch_global_us_baselines(opts \\ []) do
    %{
      us_gas_liter: fetch_wb_raw("USA", "EP.PMP.SGAS.CD", opts) || fallback_us_wb_gas_liter(),
      us_gdp_ppp: fetch_wb_raw("USA", "NY.GDP.PCAP.PP.CD", opts) || fallback_us_wb_gdp_ppp()
    }
  end

  def fetch_country_sources(iso_a3, config, preloaded, opts \\ [], us_base \\ %{}) do
    iso = String.upcase(iso_a3)
    iso2 = Map.get(@iso3_to_iso2, iso)
    bm = Map.get(preloaded.big_mac, iso)

    %{
      big_mac: bm && bm.multiplier,
      steam_digital: iso2 && Map.get(preloaded.steam_ppp, iso2),
      world_bank_ppp: fetch_wb_ppp(iso, opts),
      world_bank_gas:
        fetch_wb_gas(iso, Map.get(us_base, :us_gas_liter, fallback_us_wb_gas_liter()), opts),
      world_bank_gdp_ppp:
        fetch_wb_gdp(iso, Map.get(us_base, :us_gdp_ppp, fallback_us_wb_gdp_ppp()), opts),
      oecd_pli: fetch_oecd_pli(iso, opts),
      imf_ppp: fetch_imf_ppp(iso, bm && bm.dollar_ex, opts),
      eurostat_pli: fetch_eurostat_pli(iso2, opts),
      numbeo_cpi: fetch_numbeo_cpi(iso2, config[:numbeo_api_key], opts),
      global_petrol:
        fetch_global_petrol(
          iso2,
          Map.get(us_base, :us_gas_liter, fallback_us_wb_gas_liter()),
          config[:global_petrol_api_key],
          opts
        )
    }
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Map.new()
  end

  def fetch_wb_ppp(iso, opts \\ []),
    do:
      with(
        v when is_number(v) and v > 0 <- fetch_wb_raw(iso, "PA.NUS.PPPC.RF", opts),
        do: Float.round(v, 4),
        else: (_ -> nil)
      )

  def fetch_wb_gas(iso, us_gas, opts \\ []),
    do:
      with(
        v when is_number(v) and v > 0 <- fetch_wb_raw(iso, "EP.PMP.SGAS.CD", opts),
        do: Float.round(v / us_gas, 4),
        else: (_ -> nil)
      )

  def fetch_wb_gdp(iso, us_gdp, opts \\ []),
    do:
      with(
        v when is_number(v) and v > 0 <- fetch_wb_raw(iso, "NY.GDP.PCAP.PP.CD", opts),
        do: Float.round(v / us_gdp, 4),
        else: (_ -> nil)
      )

  defp fetch_wb_raw(iso, ind, opts) do
    with {:ok, %{status: 200, body: [_, [%{"value" => v} | _]]}} <-
           http_get("#{@world_bank_api_base}/#{iso}/indicator/#{ind}?format=json&mrv=1", opts),
         true <- is_number(v) and v > 0,
         do: v,
         else: (_ -> nil)
  end

  def fetch_oecd_pli(iso, opts \\ []) do
    with {:ok, %{status: 200, body: %{"data" => %{"dataSets" => [%{"series" => s} | _]}}}} <-
           http_get(
             "#{@oecd_sdmx_base}/#{iso}.A.CPL...USA?lastNObservations=1&format=jsondata",
             opts
           ),
         v when is_number(v) <-
           s
           |> Map.values()
           |> List.first()
           |> get_in(["observations"])
           |> Map.values()
           |> List.first()
           |> List.first(),
         do: Float.round(v / 100.0, 4),
         else: (_ -> nil)
  end

  def fetch_imf_ppp(_iso, ex, _opts) when not is_number(ex) or ex <= 0, do: nil

  def fetch_imf_ppp(iso, ex, opts) do
    with {:ok, %{status: 200, body: %{"values" => %{"PPPEX" => %{^iso => yrs}}}}} <-
           http_get("#{@imf_weo_base}/#{iso}", opts),
         yr when not is_nil(yr) <- yrs |> Map.keys() |> Enum.max(fn -> nil end),
         ppp when is_number(ppp) and ppp > 0 <- Map.get(yrs, yr),
         do: Float.round(ppp / ex, 4),
         else: (_ -> nil)
  end

  def fetch_eurostat_pli(nil, _opts), do: nil

  def fetch_eurostat_pli(iso2, opts) do
    geo = if iso2 == "GR", do: "EL", else: if(iso2 == "GB", do: "UK", else: iso2)

    with {:ok,
          %{
            status: 200,
            body: %{
              "value" => vals,
              "dimension" => %{"geo" => %{"category" => %{"index" => idx}}}
            }
          }} <-
           http_get(
             "#{@eurostat_api_base}?format=JSON&geo=#{geo}&geo=US&na_item=PLI_EU27_2020&ppp_cat=GDP&lastTimePeriod=1",
             opts
           ),
         g_pos when is_integer(g_pos) <- Map.get(idx, geo),
         u_pos when is_integer(u_pos) <- Map.get(idx, "US"),
         g_val when is_number(g_val) and g_val > 0 <- Map.get(vals, "#{g_pos}"),
         u_val when is_number(u_val) and u_val > 0 <- Map.get(vals, "#{u_pos}"),
         do: Float.round(g_val / u_val, 4),
         else: (_ -> nil)
  end

  def fetch_numbeo_cpi(_iso2, nil, _opts), do: nil
  def fetch_numbeo_cpi(nil, _key, _opts), do: nil

  def fetch_numbeo_cpi(iso2, api_key, opts) do
    with {:ok, %{status: 200, body: %{"cpi_index" => cpi}}} <-
           http_get("#{@numbeo_api_base}?api_key=#{api_key}&country=#{iso2}", opts),
         true <- is_number(cpi) and cpi > 0,
         do: Float.round(cpi / 100.0, 4),
         else: (_ -> nil)
  end

  def fetch_global_petrol(_iso2, _us_gas, nil, _opts), do: nil
  def fetch_global_petrol(nil, _us_gas, _key, _opts), do: nil

  def fetch_global_petrol(iso2, us_gas, api_key, opts) do
    with {:ok, %{status: 200, body: %{"price_usd" => price}}} <-
           http_get("#{@global_petrol_base}?api_key=#{api_key}&country=#{iso2}", opts),
         p when p > 0 <- parse_float(price),
         do: Float.round(p / us_gas, 4),
         else: (_ -> nil)
  end

  defp http_get(url, opts, extra \\ []),
    do: Req.get(url, Keyword.merge(Keyword.get(opts, :req_options, []), extra))

  defp parse_float(v) when is_binary(v),
    do:
      (case Float.parse(v) do
         {n, _} -> n
         :error -> 0.0
       end)

  defp parse_float(v) when is_number(v), do: v * 1.0
  defp parse_float(_), do: 0.0
end
