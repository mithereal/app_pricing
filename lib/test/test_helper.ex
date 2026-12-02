# test/test_helper.exs
Mox.defmock(ExGasbuddy.MockClient, for: ExGasbuddy.ClientBehaviour)
Application.put_env(:ex_gasbuddy, :client, ExGasbuddy.MockClient)

ExUnit.start()
