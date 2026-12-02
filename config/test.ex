import Config

config :app_pricing,
  enable_worker: true,
  warm_on_boot: false

config :app_pricing, Oban,
  testing: :inline,
  queues: [default: 5]
