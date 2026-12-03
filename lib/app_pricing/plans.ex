defmodule AppPricing.Plans do
  @iso2_to_iso3 %{
    "US" => "USA",
    "CA" => "CAN",
    "GB" => "GBR",
    "UK" => "GBR",
    "DE" => "DEU",
    "FR" => "FRA",
    "NL" => "NLD",
    "ES" => "ESP",
    "IT" => "ITA",
    "AT" => "AUT",
    "BE" => "BEL",
    "CH" => "CHE",
    "SE" => "SWE",
    "NO" => "NOR",
    "DK" => "DNK",
    "FI" => "FIN",
    "IE" => "IRL",
    "PT" => "PRT",
    "PL" => "POL",
    "BR" => "BRA",
    "MX" => "MEX",
    "CO" => "COL",
    "AR" => "ARG",
    "CL" => "CHL",
    "PE" => "PER",
    "JP" => "JPN",
    "KR" => "KOR",
    "AU" => "AUS",
    "NZ" => "NZL",
    "SG" => "SGP",
    "IN" => "IND",
    "ID" => "IDN",
    "TH" => "THA",
    "VN" => "VNM",
    "PH" => "PHL",
    "MY" => "MYS",
    "AE" => "ARE",
    "SA" => "SAU",
    "EG" => "EGY",
    "ZA" => "ZAF",
    "NG" => "NGA",
    "TR" => "TUR"
  }

  @iso3_to_currency %{
    "USA" => "USD",
    "CAN" => "CAD",
    "GBR" => "GBP",
    "DEU" => "EUR",
    "FRA" => "EUR",
    "NLD" => "EUR",
    "ESP" => "EUR",
    "ITA" => "EUR",
    "AUT" => "EUR",
    "BEL" => "EUR",
    "IRL" => "EUR",
    "PRT" => "EUR",
    "FIN" => "EUR",
    "CHE" => "CHF",
    "SWE" => "SEK",
    "NOR" => "NOK",
    "DNK" => "DKK",
    "POL" => "PLN",
    "BRA" => "BRL",
    "MEX" => "MXN",
    "COL" => "COP",
    "ARG" => "ARS",
    "CHL" => "CLP",
    "PER" => "PEN",
    "JPN" => "JPY",
    "KOR" => "KRW",
    "AUS" => "AUD",
    "NZL" => "NZD",
    "SGP" => "SGD",
    "IN" => "INR",
    "IDN" => "IDR",
    "THA" => "THB",
    "VNM" => "VND",
    "PHL" => "PHP",
    "MYS" => "MYR",
    "ARE" => "AED",
    "SAU" => "SAR",
    "EGY" => "EGP",
    "ZAF" => "ZAR",
    "NGA" => "NGN",
    "TUR" => "TRY"
  }

  # Stripe zero-decimal currencies (amount is already in smallest currency unit)
  @zero_decimal_currencies ~w(BIF CLP DJF GNF JPY KMF KRW MGA PYG RWF UGX VND VUV XAF XOF XPF)

  @doc """
  Scales `base_plans` (accepts `%Money{}` structs or numbers) for a geo map.
  Options:
    * `:min_ratio` - minimum fraction of each plan's base price (default: `0.40`)
    * `:rounding`  - `:charm` (`36.99`), `:whole` (`37.00`), or `:exact` (`37.24`) (default: `:charm`)
    * `:currency`  - `:auto` or explicit ISO currency code/atom (default: `:auto`)
    * `:format`    - `:auto` (matches input type), `:money`, `:float`, or `:cents` (Stripe integers)
  """
  def scale(base_plans, geo, opts \\ []) do
    {region_label, multiplier, iso3} = resolve_geo(geo)
    min_ratio = Keyword.get(opts, :min_ratio, 0.40)
    rounding = Keyword.get(opts, :rounding, :charm)
    output_format = Keyword.get(opts, :format, :auto)
    {currency, fx_rate} = resolve_currency(iso3, Keyword.get(opts, :currency, :auto))

    scaled_plans =
      Map.new(base_plans, fn {tier, plan_val} ->
        {tier,
         scale_single(plan_val, multiplier, min_ratio, fx_rate, currency, rounding, output_format)}
      end)

    %{
      region: region_label,
      multiplier: multiplier,
      currency: currency,
      fx_rate: fx_rate,
      plans: scaled_plans
    }
  end

  @doc """
  Converts a `%Money{}` struct or float amount into Stripe's smallest currency unit integer.
  Example: `to_stripe_cents(Money.new(:BRL, "68.99"))` => `6899`, `to_stripe_cents(2310.0, "JPY")` => `2310`.
  """
  def to_stripe_cents(%{__struct__: Money, amount: amount, currency: cur}) do
    to_stripe_cents(Decimal.to_float(amount), Atom.to_string(cur))
  end

  def to_stripe_cents(amount, currency \\ "USD") when is_number(amount) do
    if String.upcase(to_string(currency)) in @zero_decimal_currencies do
      round(amount)
    else
      round(amount * 100)
    end
  end

  defp scale_single(
         %{__struct__: Money, amount: amount},
         mult,
         min_ratio,
         fx,
         currency,
         rounding,
         fmt
       ) do
    rounded = compute_rounded(Decimal.to_float(amount), mult, min_ratio, fx, currency, rounding)
    format_output(rounded, currency, if(fmt == :auto, do: :money, else: fmt))
  end

  defp scale_single(base_price, mult, min_ratio, fx, currency, rounding, fmt)
       when is_number(base_price) do
    rounded = compute_rounded(base_price, mult, min_ratio, fx, currency, rounding)
    format_output(rounded, currency, if(fmt == :auto, do: :float, else: fmt))
  end

  defp compute_rounded(base, mult, min_ratio, fx, currency, rounding) do
    usd_adjusted = max(base * mult, base * min_ratio)
    apply_rounding(usd_adjusted * fx, currency, rounding)
  end

  defp format_output(val, currency, :money),
    do: apply(Money, :new, [String.to_atom(currency), Float.to_string(val)])

  defp format_output(val, currency, :cents), do: to_stripe_cents(val, currency)
  defp format_output(val, _currency, :float), do: val

  defp resolve_currency(iso3, :auto) do
    target = Map.get(@iso3_to_currency, iso3, "USD")

    case AppPricing.Cache.get_fx_rate(target) do
      {:ok, r} -> {target, r}
      _ -> {"USD", 1.0}
    end
  end

  defp resolve_currency(_iso3, code) when is_atom(code),
    do: resolve_currency(nil, Atom.to_string(code))

  defp resolve_currency(_iso3, code) when is_binary(code) do
    up = String.upcase(code)

    case AppPricing.Cache.get_fx_rate(up) do
      {:ok, r} -> {up, r}
      _ -> {"USD", 1.0}
    end
  end

  defp resolve_geo(%{country: c, region: st}) when is_binary(c) and is_binary(st) and st != "" do
    if String.upcase(c) == "US" do
      up_st = String.upcase(st)

      case AppPricing.get_us_state_price(up_st) do
        {:ok, %{dampened_multiplier: m}} -> {"US-#{up_st}", m, "USA"}
        _ -> {"US-DEFAULT", 1.0, "USA"}
      end
    else
      resolve_country(c)
    end
  end

  defp resolve_geo(%{country: c}) when is_binary(c), do: resolve_country(c)
  defp resolve_geo(_), do: {"DEFAULT", 1.0, "USA"}

  defp resolve_country(code) do
    up = String.upcase(code)
    iso3 = if String.length(up) == 2, do: Map.get(@iso2_to_iso3, up, up), else: up

    case AppPricing.get_price_for_country(iso3) do
      {:ok, %{region: reg, dampened_multiplier: m}} -> {reg, m, iso3}
      _ -> {"DEFAULT", 1.0, iso3}
    end
  end

  defp apply_rounding(val, currency, _mode) when currency in @zero_decimal_currencies,
    do: Float.round(round(val / 10.0) * 10.0, 0)

  defp apply_rounding(val, _cur, :exact), do: Float.round(val * 1.0, 2)
  defp apply_rounding(val, _cur, :whole), do: Float.round(val * 1.0, 0)
  defp apply_rounding(val, _cur, :charm) when val < 10.0, do: Float.round(val * 1.0, 2)
  defp apply_rounding(val, _cur, :charm), do: Float.round(val * 1.0, 0) - 0.01
end
