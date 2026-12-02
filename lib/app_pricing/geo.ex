defmodule AppPricing.Geo do
  @moduledoc """
  Extracts visitor `%{country: iso2, region: state_or_subdivision}` from:
    1. `:oci`        - Oracle Cloud Infrastructure (OCI) Load Balancer / WAF headers
    2. `:cloudflare` - Cloudflare / Fastly / Fly.io CDN edge headers
    3. `:geolix`     - Local MaxMind GeoLite2/GeoIP2 MMDB lookup via `Geolix`
    4. `:auto`       - Cascades OCI -> Cloudflare -> Geolix -> fallback (default)
  """

  @doc """
  Resolves `%{country: ..., region: ...}` from a `Plug.Conn` (or header/IP map).
  Options:
    * `:strategy` - `:auto` (default), `:oci`, `:cloudflare`, or `:geolix`
    * `:default_country` - fallback ISO-2 country code (default: `"US"`)
  """
  def from_conn(conn, opts \\ []) do
    strategy = Keyword.get(opts, :strategy, Application.get_env(:app_pricing, :geo_strategy, :auto))
    default_country = Keyword.get(opts, :default_country, "US")

    result =
      case strategy do
        :oci -> from_oci_headers(conn)
        :cloudflare -> from_cloudflare_headers(conn)
        :geolix -> from_geolix(conn)
        :auto -> from_oci_headers(conn) || from_cloudflare_headers(conn) || from_geolix(conn)
      end

    result || %{country: default_country, region: nil, source: :default}
  end

  # 1. Oracle Cloud Infrastructure (OCI) WAF / Flexible Load Balancer Headers
  def from_oci_headers(conn) do
    country = get_header(conn, "x-oci-geo-country") || get_header(conn, "x-oracle-geo-country")
    region = get_header(conn, "x-oci-geo-region") || get_header(conn, "x-oracle-geo-region")

    if present?(country) do
      %{country: String.upcase(country), region: normalize_region(region), source: :oci}
    end
  end

  # 2. Cloudflare / Standard CDN Edge Headers
  def from_cloudflare_headers(conn) do
    country = get_header(conn, "cf-ipcountry") || get_header(conn, "cloudfront-viewer-country")
    region = get_header(conn, "cf-region-code") || get_header(conn, "cloudfront-viewer-country-region")

    if present?(country) and String.upcase(country) not in ["XX", "T1"] do
      %{country: String.upcase(country), region: normalize_region(region), source: :cloudflare}
    end
  end

  # 3. Local MaxMind MMDB IP Lookup via Geolix (for direct OCI Compute VMs)
  def from_geolix(conn) do
    ip = extract_client_ip(conn)

    if Code.ensure_loaded?(Geolix) and not is_nil(ip) do
      try do
        res = apply(Geolix, :lookup, [ip])
        city = Map.get(res, :city) || Map.get(res, :country) || %{}
        country = get_in(city, [Access.key(:country), Access.key(:iso_code)])
        subs = get_in(city, [Access.key(:subdivisions)]) || []
        region = case subs do [first | _] -> Map.get(first, :iso_code); _ -> nil end

        if present?(country) do
          %{country: String.upcase(country), region: normalize_region(region), source: :geolix}
        end
      rescue
        _ -> nil
      catch
        :exit, _ -> nil
      end
    end
  end

  # --- Header & Forwarded IP Helpers ---

  defp get_header(%{req_headers: headers}, name) do
    Enum.find_value(headers, fn {k, v} -> if String.downcase(k) == name, do: String.trim(v) end)
  end
  defp get_header(_, _), do: nil

  defp extract_client_ip(conn) do
    forwarded = get_header(conn, "cf-connecting-ip") || get_header(conn, "x-real-ip") || get_header(conn, "x-forwarded-for")

    with ip_str when is_binary(ip_str) <- forwarded |> to_string() |> String.split(",") |> List.first(),
         {:ok, parsed_ip} <- :inet.parse_address(String.to_charlist(String.trim(ip_str))) do
      parsed_ip
    else
      _ -> Map.get(conn, :remote_ip)
    end
  end

  defp normalize_region(val) when is_binary(val) and val != "", do: val |> String.split("-") |> List.last() |> String.upcase()
  defp normalize_region(_), do: nil

  defp present?(val) when is_binary(val), do: String.trim(val) != ""
  defp present?(_), do: false
end
