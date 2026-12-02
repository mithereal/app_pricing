defmodule AppPricing do
  @moduledoc """
  Core module for regional pricing calculations and batch dataset syncing.
  Delegates config reads to `AppPricing.Config` and storage to `AppPricing.Cache`.
  """

  @us_states ~w(
    AL AK AZ AR CA CO CT DE FL GA HI ID IL IN IA KS KY LA ME MD
    MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC
    SD TN TX UT VT VA WA WV WI WY
  )

  # ---------------------------------------------------------------------------
  # RUNTIME LOOKUPS
  # ---------------------------------------------------------------------------

  @doc "Gets cached pricing for a U.S. state (e.g. \"AZ\")."
  def get_us_state_price(state_abbr), do: AppPricing.Cache.get_us_state(state_abbr)

  @doc "Gets cached pricing for an international area (e.g. \"LATAM\", \"EU_WEST\")."
  def get_intl_region_price(region_code), do: AppPricing.Cache.get_intl_region(region_code)

  @doc "Resolves a 3-letter country ISO code (e.g. \"BRA\") to its configured region's pricing."
  def get_price_for_country(iso_a3) do
    iso = String.upcase(iso_a3)

    region =
      Enum.find_value(get_config().intl_regions, fn {region_name, countries} ->
        if iso in Enum.map(countries, &String.upcase/1), do: region_name
      end)

    case region do
      nil -> {:error, :unmapped_country}
      region_name -> get_intl_region_price(region_name)
    end
  end

  @doc "Returns all cached pricing entries grouped by :us_state and :intl_region."
  def dump_cache, do: AppPricing.Cache.all()

  # ---------------------------------------------------------------------------
  # BATCH SYNC ENTRYPOINTS (Called by Oban Worker)
  # ---------------------------------------------------------------------------

  @doc "Syncs all 50 U.S. states from online datasets into the configured cache."
  def sync_all_us_states(opts \\ []) do
    config = get_config()
    states = Keyword.get(opts, :states, @us_states)
    us_avg_gas = AppPricing.Datasets.fetch_national_avg_gas(opts)

    states
    |> Task.async_stream(
      fn state ->
        state = String.upcase(state)
        {sources, meta} = AppPricing.Datasets.fetch_us_state_sources(state, config, us_avg_gas, opts)
        raw_multiplier = average_multipliers(sources)

        pricing =
          calculate_price(
            config.base_usd_price,
            raw_multiplier,
            config.us_dampener,
            config.min_floor_price
          )
          |> Map.merge(%{state: state, sources: sources, source_meta: meta})

        AppPricing.Cache.put_us_state(state, pricing)
        {state, pricing}
      end,
      max_concurrency: Keyword.get(opts, :max_concurrency, 5),
      timeout: 20_000,
      on_timeout: :kill_task
    )
    |> Stream.run()

    :ok
  end

  @doc "Syncs all configured international regions from online datasets into the configured cache."
  def sync_all_intl_regions(opts \\ []) do
    config = get_config()
    big_mac_index = AppPricing.Datasets.fetch_big_mac_index(opts)

    Enum.each(config.intl_regions, fn {region_name, iso_list} ->
      region_key = String.upcase(region_name)

      country_data =
        iso_list
        |> Task.async_stream(
          fn iso ->
            iso = String.upcase(iso)
            sources = AppPricing.Datasets.fetch_country_sources(iso, big_mac_index, opts)
            {iso, %{multiplier: average_multipliers(sources), sources: sources}}
          end,
          max_concurrency: Keyword.get(opts, :max_concurrency, 5),
          timeout: 20_000,
          on_timeout: :kill_task
        )
        |> Enum.reduce(%{}, fn
          {:ok, {iso, data}}, acc -> Map.put(acc, iso, data)
          _, acc -> acc
        end)

      raw_region_multiplier =
        if map_size(country_data) > 0 do
          sum = Enum.reduce(country_data, 0.0, fn {_iso, d}, acc -> acc + d.multiplier end)
          Float.round(sum / map_size(country_data), 4)
        else
          1.0
        end

      pricing =
        calculate_price(
          config.base_usd_price,
          raw_region_multiplier,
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

  # ---------------------------------------------------------------------------
  # DAMPENER, FLOOR & CONFIG DELEGATION
  # ---------------------------------------------------------------------------

  @doc "Applies the dampener toward 1.0 and enforces the minimum floor price."
  def calculate_price(base_price, raw_multiplier, dampener, floor_price) do
    dampened_multiplier = 1.0 + (raw_multiplier - 1.0) * dampener
    calculated = base_price * dampened_multiplier
    final_price = max(Float.round(calculated, 2), floor_price)

    %{
      base_usd_price: base_price,
      raw_multiplier: Float.round(raw_multiplier, 4),
      dampener: dampener,
      dampened_multiplier: Float.round(dampened_multiplier, 4),
      recommended_usd_price: final_price,
      updated_at: DateTime.utc_now()
    }
  end

  def get_config, do: AppPricing.Config.get()

  defp average_multipliers(sources_map) when map_size(sources_map) == 0, do: 1.0
  defp average_multipliers(sources_map) do
    vals = Map.values(sources_map)
    Float.round(Enum.sum(vals) / length(vals), 4)
  end
end
