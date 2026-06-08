defmodule Solaris.Config do
  @moduledoc """
  Runtime configuration for the Solaris client.

  All values can be set via `config :solaris, key: value` and are read
  at runtime so they work with `Config.Provider` and `runtime.exs`.

  ## Required

  - `:client_id` — OAuth2 client ID
  - `:client_secret` — OAuth2 client secret

  ## Optional

  | Key | Default | Description |
  |-----|---------|-------------|
  | `:environment` | `:sandbox` | `:sandbox` or `:production` |
  | `:timeout` | `30_000` | HTTP receive timeout in milliseconds |
  | `:max_retries` | `3` | Retry count for 429/5xx responses |
  | `:pool_size` | `10` | Finch connection pool size |
  | `:api_version` | `nil` | Default `Solaris-Version` header |
  | `:telemetry_prefix` | `[:solaris]` | Telemetry event prefix |
  | `:rate_limit_scale_ms` | `1_000` | Rate limiter window in ms |
  | `:rate_limit_limit` | `100` | Max requests per window |
  | `:webhook_secret` | `nil` | HMAC secret for webhook signature verification |
  | `:base_url_override` | `nil` | Override base URL (used in tests) |

  ## Example

      # config/runtime.exs
      config :solaris,
        client_id: System.fetch_env!("SOLARIS_CLIENT_ID"),
        client_secret: System.fetch_env!("SOLARIS_CLIENT_SECRET"),
        environment: :production,
        webhook_secret: System.get_env("SOLARIS_WEBHOOK_SECRET")
  """

  @sandbox_url "https://api.solaris-sandbox.de"
  @production_url "https://api.solarisbank.de"

  @type t :: %__MODULE__{
          client_id: String.t() | nil,
          client_secret: String.t() | nil,
          environment: :sandbox | :production,
          timeout: pos_integer(),
          max_retries: non_neg_integer(),
          pool_size: pos_integer(),
          api_version: String.t() | nil,
          telemetry_prefix: [atom()],
          rate_limit_scale_ms: pos_integer(),
          rate_limit_limit: pos_integer(),
          webhook_secret: String.t() | nil,
          base_url_override: String.t() | nil
        }

  defstruct client_id: nil,
            client_secret: nil,
            environment: :sandbox,
            timeout: 30_000,
            max_retries: 3,
            pool_size: 10,
            api_version: nil,
            telemetry_prefix: [:solaris],
            rate_limit_scale_ms: 1_000,
            rate_limit_limit: 100,
            webhook_secret: nil,
            base_url_override: nil

  @doc "Returns the current runtime config as a `%Solaris.Config{}` struct."
  @spec get() :: t()
  def get do
    %__MODULE__{
      client_id: fetch(:client_id),
      client_secret: fetch(:client_secret),
      environment: fetch(:environment, :sandbox),
      timeout: fetch(:timeout, 30_000),
      max_retries: fetch(:max_retries, 3),
      pool_size: fetch(:pool_size, 10),
      api_version: fetch(:api_version, nil),
      telemetry_prefix: fetch(:telemetry_prefix, [:solaris]),
      rate_limit_scale_ms: fetch(:rate_limit_scale_ms, 1_000),
      rate_limit_limit: fetch(:rate_limit_limit, 100),
      webhook_secret: fetch(:webhook_secret, nil),
      base_url_override: fetch(:base_url_override, nil)
    }
  end

  @doc """
  Validates required config keys are present. Raises `ArgumentError` on failure.

  Call once at application startup to surface config errors early.
  """
  @spec validate!() :: :ok
  def validate! do
    cfg = get()

    unless cfg.client_id,
      do: raise(ArgumentError, "Solaris: :client_id is required in config :solaris")

    unless cfg.client_secret,
      do: raise(ArgumentError, "Solaris: :client_secret is required in config :solaris")

    unless cfg.environment in [:sandbox, :production],
      do: raise(ArgumentError, "Solaris: :environment must be :sandbox or :production")

    :ok
  end

  @doc "Returns the base API URL for the current environment."
  @spec base_url() :: String.t()
  def base_url do
    case fetch(:base_url_override) do
      nil ->
        case fetch(:environment, :sandbox) do
          :production -> @production_url
          _env -> @sandbox_url
        end

      override ->
        override
    end
  end

  @doc "Returns the configured environment atom."
  @spec environment() :: :sandbox | :production
  def environment, do: fetch(:environment, :sandbox)

  @doc "Returns the configured client ID."
  @spec client_id() :: String.t() | nil
  def client_id, do: fetch(:client_id)

  @doc "Returns the configured client secret."
  @spec client_secret() :: String.t() | nil
  def client_secret, do: fetch(:client_secret)

  @doc "Returns the HTTP receive timeout in milliseconds."
  @spec timeout() :: pos_integer()
  def timeout, do: fetch(:timeout, 30_000)

  @doc "Returns the maximum retry count."
  @spec max_retries() :: non_neg_integer()
  def max_retries, do: fetch(:max_retries, 3)

  @doc "Returns the webhook HMAC secret."
  @spec webhook_secret() :: String.t() | nil
  def webhook_secret, do: fetch(:webhook_secret)

  # ── Private ───────────────────────────────────────────────────────────────

  defp fetch(key, default \\ nil) do
    Application.get_env(:solaris, key, default)
  end
end
