import Config

config :app_pricing,
  # Optional parent app Nebulex cache module (omit to use built-in :ets fallback)
  # nebulex_cache: MyApp.Cache,
  # :geo_provider: :auto # :render, :oci, :edge, :geolix 
  config_key: :regional_pricing,

  # Oban worker & boot-warming flags
  enable_worker: true,      # Set `false` in dev/test to prevent external API calls
  warm_on_boot: true,       # Enqueues an Oban sync on boot if the cache is empty
  oban_instance: Oban,      # Your parent app's Oban supervision name

  # Geolocation strategy (:auto | :oci | :cloudflare | :geolix)
  geo_strategy: :auto
