defmodule Solaris.Application do
  @moduledoc false

  use Application

  @impl Application
  @spec start(Application.start_type(), term()) :: {:ok, pid()} | {:error, term()}
  def start(_type, _args) do
    children =
      [
        {Solaris.Auth, []},
        hammer_child_spec(),
        {Solaris.Telemetry, []}
      ]
      |> Enum.reject(&is_nil/1)

    opts = [strategy: :one_for_one, name: Solaris.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @spec hammer_child_spec() :: {module(), keyword()} | nil
  defp hammer_child_spec do
    if Code.ensure_loaded?(Hammer) do
      {Hammer, backend: {Hammer.Backend.ETS, [expiry_ms: 60_000 * 60, cleanup_rate_ms: 60_000]}}
    else
      nil
    end
  end
end
