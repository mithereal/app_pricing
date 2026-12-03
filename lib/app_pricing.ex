defmodule AppPricing do
  @us_states ~w(
    AL AK AZ AR CA CO CT DE FL GA HI ID IL IN IA KS KY LA ME MD
    MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC
    SD TN TX UT VT VA WA WV WI WY
  )

  defdelegate scale_plans(base_plans, geo, opts \\ []), to: AppPricing.Plans, as: :scale
  defdelegate to_stripe_cents(amount_or_money, currency \\ "USD"), to: AppPricing.Plans
  defdelegate geo_from_conn(conn, opts \\ []), to: AppPricing.Geo, as: :from_conn

  def get_us_state_price(state_abbr), do: AppPricing.Cache.get_us_state(state_abbr)
  def get_intl_region_price(region_code), do: AppPricing.Cache.get_intl_region(region_code)
  def dump_cache, do: AppPricing.Cache.all()
  def get_config, do: AppPricing.Config.get()

  def scale_plans_for_conn(base_plans, conn, opts \\ []) do
    geo = AppPricing.Geo.from_conn(conn, opts)
    scale_plans(base_plans, geo, opts) |> Map.put(:geo, geo)
  end

  def get_price_for_country(iso_a3) do
    iso = String.upcase(iso_a3)

    region =
      Enum.find_value(get_config().intl_regions, fn {name, list} ->
        if iso in Enum.map(list, &String.upcase/1), do: name
      end)

    if region, do: get_intl_region_price(region), else: {:error, :unmapped_country}
  end

  def sync_all_us_states(opts \\ []) do
    config = get_config()
    states = Keyword.get(opts, :states, @us_states)
    us_base = AppPricing.Datasets.fetch_us_baselines(config, opts)

    states
    |> Task.async_stream(
      fn state ->
        state = String.upcase(state)
        {sources, meta} = AppPricing.Datasets.fetch_us_state_sources(state, config, us_base, opts)
        raw_mult = weighted_average(sources, config.us_weights)

        pricing =
          calculate_price(
            config.base_usd_price,
            raw_mult,
            config.us_dampener,
            config.min_floor_price
          )
          |> Map.merge(%{state: state, sources: sources, source_meta: meta})

        AppPricing.Cache.put_us_state(state, pricing)
      end,
      max_concurrency: Keyword.get(opts, :max_concurrency, 5),
      timeout: 20_000,
      on_timeout: :kill_task
    )
    |> Stream.run()

    :ok
  end

  def sync_all_intl_regions(opts \\ []) do
    config = get_config()

    preloaded = %{
      big_mac: AppPricing.Datasets.fetch_big_mac_index(opts),
      steam_ppp: AppPricing.Datasets.fetch_steam_digital_parity(opts)
    }

    us_base = AppPricing.Datasets.fetch_global_us_baselines(opts)

    Enum.each(config.intl_regions, fn {region_name, iso_list} ->
      region_key = String.upcase(region_name)

      country_data =
        iso_list
        |> Task.async_stream(
          fn iso ->
            iso = String.upcase(iso)

            sources =
              AppPricing.Datasets.fetch_country_sources(iso, config, preloaded, opts, us_base)

            {iso, %{multiplier: weighted_average(sources, config.intl_weights), sources: sources}}
          end,
          max_concurrency: Keyword.get(opts, :max_concurrency, 5),
          timeout: 20_000,
          on_timeout: :kill_task
        )
        |> Enum.reduce(%{}, fn
          {:ok, {iso, data}}, acc -> Map.put(acc, iso, data)
          _, acc -> acc
        end)

      raw_mult =
        if map_size(country_data) > 0,
          do:
            Float.round(
              Enum.reduce(country_data, 0.0, fn {_, d}, acc -> acc + d.multiplier end) /
                map_size(country_data),
              4
            ),
          else: 1.0

      pricing =
        calculate_price(
          config.base_usd_price,
          raw_mult,
          config.intl_dampener,
          config.min_floor_price
        )
        |> Map.merge(%{
          region: region_key,
          countries_included: Map.keys(country_data),
          country_breakdown: country_data
        })

      AppPricing.Cache.put_intl_region(region_key, pricing)
    end)

    :ok
  end

  def calculate_price(base, raw, dampener, floor) do
    dampened = 1.0 + (raw - 1.0) * dampener

    %{
      base_usd_price: base,
      raw_multiplier: Float.round(raw, 4),
      dampener: dampener,
      dampened_multiplier: Float.round(dampened, 4),
      recommended_usd_price: max(Float.round(base * dampened, 2), floor),
      updated_at: DateTime.utc_now()
    }
  end

  @doc "Computes a weighted mean across available sources, ignoring sources with weight <= 0."
  def weighted_average(sources_map, _weights_map) when map_size(sources_map) == 0, do: 1.0

  def weighted_average(sources_map, weights_map) do
    {weighted_sum, total_weight} =
      Enum.reduce(sources_map, {0.0, 0.0}, fn {source, val}, {sum_acc, w_acc} ->
        w = max(Map.get(weights_map, source, 1.0) * 1.0, 0.0)
        {sum_acc + val * w, w_acc + w}
      end)

    if total_weight > 0.0, do: Float.round(weighted_sum / total_weight, 4), else: 1.0
  end
end
