defmodule Solaris.Telemetry do
  @moduledoc """
  Telemetry integration for the Solaris client.

  Emits `:telemetry` events on every API request and webhook. Compatible with
  `TelemetryMetricsPrometheus`, `Telemetry.Metrics.ConsoleReporter`, etc.

  ## Events

  | Event | Measurements | Metadata |
  |-------|-------------|----------|
  | `[:solaris, :request, :start]` | `system_time` | `method, path, attempt` |
  | `[:solaris, :request, :stop]` | `duration` | `method, path, attempt, status, success` |
  | `[:solaris, :request, :exception]` | `duration` | `method, path, kind, reason` |
  | `[:solaris, :webhook, :received]` | `system_time` | `event_type, delivery_id` |
  | `[:solaris, :webhook, :processed]` | `duration` | `event_type, success` |
  | `[:solaris, :token, :refreshed]` | `system_time` | `expires_in` |
  | `[:solaris, :rate_limit, :hit]` | `system_time` | — |

  ## Attaching the default logger

      # In application.ex start/2 or a mix task
      Solaris.Telemetry.attach_default_logger(:debug)

  ## Using with Telemetry.Metrics

      defmodule MyApp.Metrics do
        def metrics do
          Solaris.Telemetry.metrics()
        end
      end
  """

  use GenServer

  require Logger

  @events [
    [:solaris, :request, :start],
    [:solaris, :request, :stop],
    [:solaris, :request, :exception],
    [:solaris, :webhook, :received],
    [:solaris, :webhook, :processed],
    [:solaris, :token, :refreshed],
    [:solaris, :rate_limit, :hit]
  ]

  @doc false
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl GenServer
  @spec init(keyword()) :: {:ok, map()}
  def init(_opts), do: {:ok, %{}}

  @doc """
  Returns a list of `Telemetry.Metrics` definitions.

  Pass the result to your metrics reporter.
  """
  @spec metrics() :: [struct()]
  def metrics do
    [
      Telemetry.Metrics.distribution(
        "solaris.request.stop.duration",
        event_name: [:solaris, :request, :stop],
        measurement: :duration,
        unit: {:native, :millisecond},
        tags: [:method, :path, :status],
        reporter_options: [buckets: [10, 50, 100, 250, 500, 1_000, 2_500, 5_000]]
      ),
      Telemetry.Metrics.counter(
        "solaris.request.stop.count",
        event_name: [:solaris, :request, :stop],
        tags: [:method, :status, :success]
      ),
      Telemetry.Metrics.counter(
        "solaris.request.exception.count",
        event_name: [:solaris, :request, :exception],
        tags: [:method, :kind]
      ),
      Telemetry.Metrics.counter(
        "solaris.webhook.received.count",
        event_name: [:solaris, :webhook, :received],
        tags: [:event_type]
      ),
      Telemetry.Metrics.distribution(
        "solaris.webhook.processed.duration",
        event_name: [:solaris, :webhook, :processed],
        measurement: :duration,
        unit: {:native, :millisecond},
        tags: [:event_type, :success]
      ),
      Telemetry.Metrics.counter(
        "solaris.rate_limit.hit.count",
        event_name: [:solaris, :rate_limit, :hit],
        tags: []
      )
    ]
  end

  @doc """
  Attaches a `Logger`-based telemetry handler for development/debugging.

  Logs every request and webhook at the specified level.

  ## Examples

      Solaris.Telemetry.attach_default_logger(:debug)
  """
  @spec attach_default_logger(Logger.level()) :: :ok | {:error, :already_exists}
  def attach_default_logger(level \\ :debug) do
    :telemetry.attach_many(
      "solaris-default-logger",
      @events,
      &__MODULE__.handle_event/4,
      %{level: level}
    )
  end

  @doc "Detaches the default logger handler attached by `attach_default_logger/1`."
  @spec detach_default_logger() :: :ok | {:error, :not_found}
  def detach_default_logger do
    :telemetry.detach("solaris-default-logger")
  end

  @doc false
  @spec handle_event([atom()], map(), map(), map()) :: :ok
  def handle_event([:solaris, :request, :stop], %{duration: duration}, meta, %{level: level}) do
    ms = System.convert_time_unit(duration, :native, :millisecond)
    status = if meta.success, do: "OK", else: "ERR #{meta.status}"

    Logger.log(
      level,
      "[Solaris] #{String.upcase(to_string(meta.method))} #{meta.path} → #{status} (#{ms}ms)"
    )
  end

  def handle_event([:solaris, :request, :exception], _measurements, meta, %{level: level}) do
    Logger.log(
      level,
      "[Solaris] #{meta.method} #{meta.path} raised #{meta.kind}: #{inspect(meta.reason)}"
    )
  end

  def handle_event([:solaris, :webhook, :received], _measurements, meta, %{level: level}) do
    Logger.log(
      level,
      "[Solaris] Webhook received: #{meta.event_type} (#{meta.delivery_id})"
    )
  end

  def handle_event([:solaris, :rate_limit, :hit], _measurements, _meta, %{level: level}) do
    Logger.log(level, "[Solaris] Client-side rate limit hit")
  end

  def handle_event(_event, _measurements, _meta, _config), do: :ok
end
