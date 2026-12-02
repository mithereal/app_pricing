defmodule AppPricing.Geo do
  @moduledoc """
  Extracts visitor `%{country: iso2, region: state_or_nil, source: atom}` from edge headers
  or local MaxMind MMDB (`Geolix`).
  Strategies: `:auto` (Render -> OCI -> AWS -> Azure -> Edge -> Geolix), `:render`, `:oci`, `:aws`, `:azure`, `:edge`, `:geolix`.
  """

  @compile_strategy Application.compile_env(:app_pricing, :geo_strategy, :auto)

  @doc """
  Resolves visitor location from a `Plug.Conn` or LiveView connect_info headers map.
  Supports compile-time default via `config :app_pricing, geo_strategy: ...` and
  optional per-call override via `opts[:strategy]`.
  """
  def from_conn(conn, opts \\ []) do
    strategy = Keyword.get(opts, :strategy, @compile_strategy)

    case resolve_by_strategy(conn, strategy) do
      %{} = geo -> geo
      nil -> default_geo(opts)
    end
  end

  # Compile-time optimized dispatch when `:strategy` matches `@compile_strategy`
  case @compile_strategy do
    :render ->
      defp resolve_by_strategy(conn, :render), do: from_render_headers(conn)

    :oci ->
      defp resolve_by_strategy(conn, :oci), do: from_oci_headers(conn)

    :aws ->
      defp resolve_by_strategy(conn, :aws), do: from_aws_headers(conn)

    :azure ->
      defp resolve_by_strategy(conn, :azure), do: from_azure_headers(conn)

    :edge ->
      defp resolve_by_strategy(conn, :edge), do: from_other_edge_headers(conn)

    :geolix ->
      defp resolve_by_strategy(conn, :geolix), do: from_geolix(conn)

    _auto ->
      defp resolve_by_strategy(conn, :auto), do: cascade_all(conn)
  end

  # Runtime fallback clauses when `opts[:strategy]` overrides `@compile_strategy`
  defp resolve_by_strategy(conn, :render), do: from_render_headers(conn)
  defp resolve_by_strategy(conn, :oci), do: from_oci_headers(conn)
  defp resolve_by_strategy(conn, :aws), do: from_aws_headers(conn)
  defp resolve_by_strategy(conn, :azure), do: from_azure_headers(conn)
  defp resolve_by_strategy(conn, :edge), do: from_other_edge_headers(conn)
  defp resolve_by_strategy(conn, :geolix), do: from_geolix(conn)
  defp resolve_by_strategy(conn, _auto), do: cascade_all(conn)

  defp cascade_all(conn) do
    from_render_headers(conn) ||
      from_oci_headers(conn) ||
      from_aws_headers(conn) ||
      from_azure_headers(conn) ||
      from_other_edge_headers(conn) ||
      from_geolix(conn)
  end

  defp default_geo(opts) do
    %{country: Keyword.get(opts, :default_country, "US"), region: nil, source: :default}
  end

  # 1. Render (Cloudflare-backed edge headers)
  def from_render_headers(conn) do
    case get_header(conn, "cf-ipcountry") do
      c when is_binary(c) and c not in ["", "XX", "T1"] ->
        %{country: String.upcase(c), region: normalize_region(get_header(conn, "cf-region-code")), source: :render}

      _ ->
        nil
    end
  end

  # 2. Oracle Cloud Infrastructure (OCI WAF / Flexible Load Balancer headers)
  def from_oci_headers(conn) do
    country = get_header(conn, "x-oci-geo-country") || get_header(conn, "x-oracle-geo-country")
    region = get_header(conn, "x-oci-geo-region") || get_header(conn, "x-oracle-geo-region")

    case country do
      c when is_binary(c) and c != "" ->
        %{country: String.upcase(c), region: normalize_region(region), source: :oci}

      _ ->
        nil
    end
  end

  # 3. AWS CloudFront headers
  def from_aws_headers(conn) do
    case get_header(conn, "cloudfront-viewer-country") do
      c when is_binary(c) and c not in ["", "XX"] ->
        %{country: String.upcase(c), region: normalize_region(get_header(conn, "cloudfront-viewer-country-region")), source: :aws}

      _ ->
        nil
    end
  end

  # 4. Microsoft Azure Front Door headers
  def from_azure_headers(conn) do
    country = get_header(conn, "x-azure-geo-country") || get_header(conn, "x-client-country")
    region = get_header(conn, "x-azure-geo-region") || get_header(conn, "x-client-region")

    case country do
      c when is_binary(c) and c not in ["", "XX"] ->
        %{country: String.upcase(c), region: normalize_region(region), source: :azure}

      _ ->
        nil
    end
  end

  # 5. Other Edge Providers (Vercel, Netlify)
  def from_other_edge_headers(conn) do
    country = get_header(conn, "x-vercel-ip-country") || get_header(conn, "x-country")
    region = get_header(conn, "x-vercel-ip-country-region")

    case country do
      c when is_binary(c) and c not in ["", "XX"] ->
        %{country: String.upcase(c), region: normalize_region(region), source: :edge}

      _ ->
        nil
    end
  end

  # 6. Local MaxMind GeoLite2/GeoIP2 MMDB lookup (Fly.io, bare OCI Compute VMs, AWS ALB, Azure App Service)
  def from_geolix(conn) do
    case {Code.ensure_loaded?(Geolix), extract_client_ip(conn)} do
      {true, ip} when not is_nil(ip) ->
        try do
          res = apply(Geolix, :lookup, [ip])
          city = Map.get(res, :city) || Map.get(res, :country) || %{}
          country = get_in(city, [Access.key(:country), Access.key(:iso_code)])
          subs = get_in(city, [Access.key(:subdivisions)]) || []
          region = case subs do [first | _] -> Map.get(first, :iso_code); _ -> nil end

          case country do
            c when is_binary(c) and c != "" ->
              %{country: String.upcase(c), region: normalize_region(region), source: :geolix}

            _ ->
              nil
          end
        rescue
          _ -> nil
        end

      _ ->
        nil
    end
  end

  defp get_header(%{req_headers: headers}, name),
    do: Enum.find_value(headers, fn {k, v} -> if String.downcase(k) == name, do: String.trim(v) end)
  defp get_header(_, _), do: nil

  defp extract_client_ip(conn) do
    forwarded =
      get_header(conn, "cf-connecting-ip") ||
        get_header(conn, "true-client-ip") ||
        get_header(conn, "x-azure-clientip") ||
        get_header(conn, "fly-client-ip") ||
        get_header(conn, "x-real-ip") ||
        get_header(conn, "x-forwarded-for")

    with ip_str when is_binary(ip_str) <- forwarded |> to_string() |> String.split(",") |> List.first(),
         {:ok, parsed_ip} <- :inet.parse_address(String.to_charlist(String.trim(ip_str))),
         do: parsed_ip, else: (_ -> Map.get(conn, :remote_ip))
  end

  defp normalize_region(val) when is_binary(val) and val != "", do: val |> String.split("-") |> List.last() |> String.upcase()
  defp normalize_region(_), do: nil
end
