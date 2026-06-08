defmodule Solaris.RateLimiter do
  @moduledoc """
  Client-side rate limiter built on Hammer's ETS backend.

  Prevents hitting the Solaris API's server-side rate limits (HTTP 429) by
  throttling outgoing requests at the application level. Uses a sliding-window
  token-bucket algorithm.

  ## Configuration

      config :solaris,
        rate_limit_scale_ms: 1_000,  # 1-second window
        rate_limit_limit: 100        # max 100 requests per window

  ## Usage

  `Solaris.Client` does **not** call this automatically — it is intended for
  higher-level wrappers that want proactive throttling rather than reactive retry.

      case Solaris.RateLimiter.check() do
        :ok -> proceed()
        {:error, :rate_limited} -> wait_and_retry()
      end
  """

  use GenServer

  alias Solaris.Config

  @bucket_key "solaris_api"

  @doc false
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl GenServer
  @spec init(keyword()) :: {:ok, map()}
  def init(_opts), do: {:ok, %{}}

  @doc """
  Checks and increments the rate-limit counter for the current window.

  Returns `:ok` when within limits, `{:error, :rate_limited}` when exhausted.
  Fails open if Hammer is unavailable (ETS not started, etc.).
  """
  @spec check() :: :ok | {:error, :rate_limited}
  def check do
    cfg = Config.get()

    case Hammer.check_rate(@bucket_key, cfg.rate_limit_scale_ms, cfg.rate_limit_limit) do
      {:allow, _count} ->
        :ok

      {:deny, _limit} ->
        :telemetry.execute(
          cfg.telemetry_prefix ++ [:rate_limit, :hit],
          %{system_time: System.system_time()},
          %{}
        )

        {:error, :rate_limited}
    end

    # Fail open: Hammer not started (test teardown) or ETS unavailable.
  rescue
    UndefinedFunctionError -> :ok
    ErlangError -> :ok
  end

  @doc "Returns current request count, limit, and remaining capacity."
  @spec status() :: %{
          count: non_neg_integer(),
          limit: non_neg_integer(),
          remaining: non_neg_integer()
        }
  def status do
    cfg = Config.get()
    limit = cfg.rate_limit_limit

    count =
      case Hammer.inspect_bucket(@bucket_key, cfg.rate_limit_scale_ms, limit) do
        {:ok, {n, _count_reset, _window, _limit, _rem}} -> n
        _other -> 0
      end

    %{count: count, limit: limit, remaining: max(0, limit - count)}
    # Fail open: same policy as check/0.
  rescue
    UndefinedFunctionError -> %{count: 0, limit: 0, remaining: 0}
    ErlangError -> %{count: 0, limit: 0, remaining: 0}
  end
end
