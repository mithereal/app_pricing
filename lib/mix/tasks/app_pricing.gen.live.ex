defmodule Mix.Tasks.AppPricing.Gen.Live do
  @shortdoc "Generates a Phoenix LiveView admin dashboard for AppPricing"
  @moduledoc """
  Generates a Phoenix LiveView page in your parent application to inspect
  regional pricing multipliers, source breakdowns, and trigger Oban syncs.

      mix app_pricing.gen.live
      mix app_pricing.gen.live MyAppWeb.Admin.RegionalPricingLive
  """
  use Mix.Task

  @impl Mix.Task
  def run(args) do
    app_module = Mix.Project.config()[:app] |> to_string() |> Macro.camelize()
    web_module = "#{app_module}Web"
    target_module = List.first(args) || "#{web_module}.RegionalPricingLive"

    file_path =
      target_module
      |> String.split(".")
      |> Enum.map(&Macro.underscore/1)
      |> Path.join()
      |> then(&Path.join("lib", "#{&1}.ex"))

    File.mkdir_p!(Path.dirname(file_path))
    File.write!(file_path, template(target_module, web_module))

    Mix.shell().info("""
    * creating #{file_path}

    Add the route to your Phoenix router (inside an admin live_session):

        live "/admin/regional-pricing", #{target_module}
    """)
  end

  defp template(module_name, web_module) do
    """
    defmodule #{module_name} do
      use #{web_module}, :live_view

      @impl true
      def mount(_params, _session, socket) do
        {:ok, assign_pricing_data(socket)}
      end

      @impl true
      def handle_event("sync", %{"scope" => scope}, socket) do
        args = if scope == "all", do: %{}, else: %{"scope" => scope}
        %{} |> Map.merge(args) |> AppPricing.Workers.SyncWorker.new() |> Oban.insert()
        {:noreply, socket |> put_flash(:info, "Sync queued (\#{scope})") |> assign_pricing_data()}
      end

      defp assign_pricing_data(socket) do
        cache = AppPricing.dump_cache()
        us_states = Map.get(cache, :us_state, []) |> Enum.sort_by(fn {st, _} -> st end)
        intl_regions = Map.get(cache, :intl_region, []) |> Enum.sort_by(fn {reg, _} -> reg end)
        assign(socket, us_states: us_states, intl_regions: intl_regions, config: AppPricing.get_config())
      end
    """
  end
end
      # Append this inside `template/2` right before the closing `end` of the generated module:
      @impl true
      def render(assigns) do
        ~H\"\"\"
        <div class="max-w-6xl mx-auto p-6 space-y-8">
          <div class="flex items-center justify-between">
            <div>
              <h1 class="text-2xl font-bold">Regional Pricing & PPP Multipliers</h1>
              <p class="text-sm text-gray-500">
                Base: $<%= @config.base_usd_price %> | Floor: $<%= @config.min_floor_price %> |
                US Dampener: <%= @config.us_dampener %> | Intl Dampener: <%= @config.intl_dampener %>
              </p>
            </div>
            <div class="space-x-2">
              <button phx-click="sync" phx-value-scope="us_only" class="px-3 py-1.5 bg-gray-800 text-white rounded text-sm">Sync US</button>
              <button phx-click="sync" phx-value-scope="intl_only" class="px-3 py-1.5 bg-gray-800 text-white rounded text-sm">Sync Intl</button>
              <button phx-click="sync" phx-value-scope="all" class="px-3 py-1.5 bg-indigo-600 text-white rounded text-sm">Sync All</button>
            </div>
          </div>

          <section>
            <h2 class="text-lg font-semibold mb-3">International Regions (<%= length(@intl_regions) %>)</h2>
            <div class="grid grid-cols-1 md:grid-cols-3 gap-4">
              <div :for={{region, data} <- @intl_regions} class="border rounded-lg p-4 bg-white shadow-sm">
                <div class="flex justify-between font-bold text-base">
                  <span><%= region %></span>
                  <span><%= data.dampened_multiplier %>x ($<%= data.recommended_usd_price %>)</span>
                </div>
                <p class="text-xs text-gray-500 mt-1">Raw: <%= data.raw_multiplier %>x | Countries: <%= Enum.join(data.countries_included, ", ") %></p>
              </div>
            </div>
          </section>

          <section>
            <h2 class="text-lg font-semibold mb-3">U.S. States (<%= length(@us_states) %>)</h2>
            <div class="overflow-x-auto border rounded-lg">
              <table class="min-w-full divide-y divide-gray-200 text-sm">
                <thead class="bg-gray-50">
                  <tr>
                    <th class="px-4 py-2 text-left">State</th>
                    <th class="px-4 py-2 text-left">Raw</th>
                    <th class="px-4 py-2 text-left">Dampened</th>
                    <th class="px-4 py-2 text-left">Sample ($<%= @config.base_usd_price %>)</th>
                    <th class="px-4 py-2 text-left">Active Sources</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100 bg-white">
                  <tr :for={{state, data} <- @us_states}>
                    <td class="px-4 py-2 font-medium"><%= state %></td>
                    <td class="px-4 py-2"><%= data.raw_multiplier %>x</td>
                    <td class="px-4 py-2 font-semibold"><%= data.dampened_multiplier %>x</td>
                    <td class="px-4 py-2">$<%= data.recommended_usd_price %></td>
                    <td class="px-4 py-2 text-xs text-gray-500"><%= Map.keys(data.sources) |> Enum.join(", ") %></td>
                  </tr>
                </tbody>
              </table>
            </div>
          </section>
        </div>
        \"\"\"
      end
    end
    """
  end
end
