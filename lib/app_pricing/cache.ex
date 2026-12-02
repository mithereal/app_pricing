defmodule AppPricing.Cache do
  @moduledoc """
  Unified cache layer for regional pricing data.
  Uses the parent app's configured `Nebulex` cache module directly when present,
  or falls back to an internal `:ets` table for standalone completeness.
  """
  use GenServer

  @ets_table :regional_pricing_ets
  @namespace :app_pricing_data

  # ---------------------------------------------------------------------------
  # SUPERVISION (Only initializes ETS if no parent Nebulex cache is configured)
  # ---------------------------------------------------------------------------

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  @impl true
  def init(:ok) do
    if is_nil(parent_nebulex()) and :ets.whereis(@ets_table) == :undefined do
      :ets.new(@ets_table, [:named_table, :set, :public, read_concurrency: true])
    end

    {:ok, %{}}
  end

  # ---------------------------------------------------------------------------
  # PUBLIC READ / WRITE API
  # ---------------------------------------------------------------------------

  @doc "Fetches cached pricing for a U.S. state (e.g., \"AZ\")."
  def get_us_state(state_abbr), do: get({:us_state, String.upcase(state_abbr)})

  @doc "Fetches cached pricing for an international area (e.g., \"LATAM\")."
  def get_intl_region(region_code), do: get({:intl_region, String.upcase(region_code)})

  @doc "Stores pricing data for a U.S. state."
  def put_us_state(state_abbr, payload), do: put({:us_state, String.upcase(state_abbr)}, payload)

  @doc "Stores pricing data for an international area."
  def put_intl_region(region_code, payload), do: put({:intl_region, String.upcase(region_code)}, payload)

  @doc "Returns all cached entries grouped by `:us_state` and `:intl_region`."
  def all do
    case parent_nebulex() do
      nil ->
        ensure_ets!()

        :ets.tab2list(@ets_table)
        |> Enum.group_by(fn {{type, _id}, _val} -> type end, fn {{_type, id}, val} -> {id, val} end)

      cache_mod ->
        all_from_nebulex(cache_mod)
    end
  end

  # ---------------------------------------------------------------------------
  # BACKEND DISPATCH (Parent Nebulex Primary -> Built-in ETS Fallback)
  # ---------------------------------------------------------------------------

  defp get(key) do
    case parent_nebulex() do
      nil ->
        ensure_ets!()

        case :ets.lookup(@ets_table, key) do
          [{^key, data}] -> {:ok, data}
          [] -> {:error, :not_cached}
        end

      cache_mod ->
        case apply(cache_mod, :get, [{@namespace, key}]) do
          nil -> {:error, :not_cached}
          data -> {:ok, data}
        end
    end
  end

  defp put(key, payload) do
    case parent_nebulex() do
      nil ->
        ensure_ets!()
        :ets.insert(@ets_table, {key, payload})
        :ok

      cache_mod ->
        apply(cache_mod, :put, [{@namespace, key}, payload])
        :ok
    end
  end

  defp all_from_nebulex(cache_mod) do
    if function_exported?(cache_mod, :all, 0) do
      apply(cache_mod, :all, [])
      |> Enum.filter(&match?({@namespace, _}, &1))
      |> Enum.reduce(%{}, fn {@namespace, {type, id}}, acc ->
        case apply(cache_mod, :get, [{@namespace, {type, id}}]) do
          nil -> acc
          val -> Map.update(acc, type, [{id, val}], &[{id, val} | &1])
        end
      end)
    else
      %{}
    end
  end

  defp parent_nebulex do
    cache_mod = Application.get_env(:app_pricing, :nebulex_cache)

    if Code.ensure_loaded?(Nebulex) and is_atom(cache_mod) and not is_nil(cache_mod) and
         function_exported?(cache_mod, :get, 1) do
      cache_mod
    else
      nil
    end
  end

  defp ensure_ets! do
    if :ets.whereis(@ets_table) == :undefined do
      :ets.new(@ets_table, [:named_table, :set, :public, read_concurrency: true])
    end
  end
end
