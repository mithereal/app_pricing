import Config
# Optional: point to your parent app's Nebulex cache module
config :app_pricing,
  # Point directly to your parent app's Nebulex cache module
  # nebulex_cache: MyApp.Cache,
  # Key in MyApp.Cache holding your pricing rules (base_usd_price, dampeners, intl_regions, etc.)
  config_key: :regional_pricing
