defmodule AppPricing.Cldr do
  use Cldr,
    locales: ["en"],
    default_locale: "en",
    gettext: AppPricing.Gettext
end
