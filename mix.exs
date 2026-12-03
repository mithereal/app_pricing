# mix.exs
defmodule AppPricing.MixProject do
  use Mix.Project

  def project do
    [
      app: :app_pricing,
      version: "0.1.0",
      elixir: "~> 1.15",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description: "Regional and purchasing-power-parity (PPP) pricing engine for Elixir.",
      package: [
        licenses: ["MIT"],
        links: %{"GitHub" => "https://github.com/mithereal/ex_app_pricing"}
      ]
    ]
  end

  def application do
    [
      extra_applications: [:logger, :inets, :ssl],
      mod: {AppPricing.Application, []}
    ]
  end

  defp deps do
    [
      # Core runtime dependencies
      {:req, "~> 0.5.0"},
      {:nimble_csv, "~> 1.2"},
      {:oban, "~> 2.18"},
      {:ex_gasbuddy, github: "mitherealpub/ex_gasbuddy"},
      {:gasoline_price, "~> 0.3.1"},
      {:tesla, "~> 1.4", override: true},

      # Optional parent-app integrations
      {:nebulex, "~> 2.6", optional: true},
      {:geolix, "~> 2.0", optional: true},
      {:geolix_adapter_mmdb2, "~> 0.6.0", optional: true},

      # Test dependencies
      {:mox, "~> 1.1", only: :test},
      {:plug, "~> 1.16", only: :test}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]
end
