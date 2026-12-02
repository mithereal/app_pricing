# config/test.exs
import Config

config :app_pricing, Oban,
  testing: :inline,
  queues: [default: 5]
