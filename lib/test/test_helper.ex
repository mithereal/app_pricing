Mox.defmock(ExGasbuddy.MockClient, for: ExGasbuddy.ClientBehaviour)
Application.put_env(:ex_gasbuddy, :client, ExGasbuddy.MockClient)

Mox.defmock(AppPricing.MockDatasetProvider, for: AppPricing.Dataset.Behaviour)

ExUnit.start()
