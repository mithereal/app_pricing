import Config

config :app_pricing,
  # Optional parent app Nebulex cache module (omit to use built-in :ets fallback)
  # nebulex_cache: MyApp.Cache,
  config_key: :regional_pricing,

  # Oban worker & boot-warming flags
  # Set `false` in dev/test to prevent external API calls
  enable_worker: true,
  # Enqueues an Oban sync on boot if the cache is empty
  warm_on_boot: true,
  # Your parent app's Oban supervision name
  oban_instance: Oban,

  # Geolocation strategy (:auto | :oci | :cloudflare | :geolix)
  geo_strategy: :auto

config :ex_cldr, default_backend: AppPricing.Cldr
config :ex_money, default_cldr_backend: AppPricing.Cldr
