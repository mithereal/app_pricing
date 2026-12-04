defmodule AppPricing.Dataset.Behaviour do
  @callback get(atom()) :: number() | nil

    defdelegate fetch(key), to: AppPricing.Config, as: :get
end