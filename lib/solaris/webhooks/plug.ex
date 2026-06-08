defmodule Solaris.Webhooks.Plug do
  @moduledoc """
  A `Plug` for handling Solaris webhooks in Phoenix or any Plug-based app.

  Handles signature verification, JSON parsing, event dispatch, and
  appropriate HTTP responses in one place.

  ## Requirements

  `plug` and `plug_crypto` must be added to your deps when using this module:

      {:plug, "~> 1.15"},
      {:plug_crypto, "~> 2.0"}

  ## Setup

  ### 1. Preserve raw body before JSON parsing

  In your `endpoint.ex`:

      plug Plug.Parsers,
        parsers: [:urlencoded, :multipart, :json],
        pass: ["*/*"],
        json_decoder: Jason,
        body_reader: {Solaris.Webhooks.Plug.BodyReader, :read_body, []}

  ### 2. Add to router

      # router.ex
      post "/webhooks/solaris",
        Solaris.Webhooks.Plug,
        handler: MyApp.SolarisHandler,
        secret: System.get_env("SOLARIS_WEBHOOK_SECRET")

  ### 3. Implement your handler

      defmodule MyApp.SolarisHandler do
        @behaviour Solaris.Webhooks.Handler

        @impl true
        def handle_event("BOOKING", payload, _event) do
          MyApp.Ledger.record(payload["booking"])
          :ok
        end

        # Always include a catch-all for forward compatibility
        def handle_event(_type, _payload, _event), do: :ok
      end

  ## Options

  | Option | Required | Description |
  |--------|----------|-------------|
  | `:handler` | yes | Module implementing `Solaris.Webhooks.Handler` |
  | `:secret` | yes* | Webhook signing secret (* or set `:solaris, :webhook_secret`) |
  | `:signature_header` | no | Header name (default: `"solaris-webhook-signature"`) |
  """

  @behaviour Plug

  require Logger

  @default_sig_header "solaris-webhook-signature"

  @typep config :: %{
           handler: module(),
           secret: String.t(),
           signature_header: String.t()
         }

  @impl Plug
  @spec init(keyword()) :: config()
  def init(opts) do
    handler = Keyword.fetch!(opts, :handler)
    secret = Keyword.get(opts, :secret) || Application.get_env(:solaris, :webhook_secret)
    sig_header = Keyword.get(opts, :signature_header, @default_sig_header)

    unless secret do
      raise ArgumentError,
            "Solaris.Webhooks.Plug requires a :secret option or " <>
              ":webhook_secret set in config :solaris"
    end

    %{handler: handler, secret: secret, signature_header: sig_header}
  end

  @impl Plug
  @spec call(Plug.Conn.t(), config()) :: Plug.Conn.t()
  def call(conn, %{handler: handler, secret: secret, signature_header: sig_header}) do
    with {:ok, raw_body, conn} <- read_body(conn),
         signature <- get_signature(conn, sig_header),
         {:ok, event} <- Solaris.Webhooks.verify_and_parse(raw_body, signature, secret) do
      result = Solaris.Webhooks.dispatch(event, handler)
      handle_dispatch_result(conn, result)
    else
      {:error, :missing_signature} ->
        Logger.warning("[Solaris.Webhooks.Plug] Missing webhook signature")
        send_json(conn, 401, %{error: "missing signature"})

      {:error, :invalid_signature} ->
        Logger.warning("[Solaris.Webhooks.Plug] Invalid webhook signature")
        send_json(conn, 401, %{error: "invalid signature"})

      {:error, :parse_error} ->
        Logger.warning("[Solaris.Webhooks.Plug] Failed to parse webhook body")
        send_json(conn, 400, %{error: "invalid payload"})

      {:error, reason} ->
        Logger.error("[Solaris.Webhooks.Plug] Unexpected error: #{inspect(reason)}")
        send_json(conn, 500, %{error: "internal error"})
    end
  end

  # ── Private ───────────────────────────────────────────────────────────────

  @spec handle_dispatch_result(Plug.Conn.t(), term()) :: Plug.Conn.t()
  defp handle_dispatch_result(conn, :ok), do: send_json(conn, 200, %{status: "ok"})
  defp handle_dispatch_result(conn, {:ok, _value}), do: send_json(conn, 200, %{status: "ok"})

  defp handle_dispatch_result(conn, {:error, reason}) do
    Logger.error("[Solaris.Webhooks.Plug] Handler error: #{inspect(reason)}")
    # Return 200 anyway — Solaris retries on non-2xx, which risks duplicate processing
    send_json(conn, 200, %{status: "error", message: "Handler error"})
  end

  @spec read_body(Plug.Conn.t()) ::
          {:ok, binary(), Plug.Conn.t()} | {:error, term()}
  defp read_body(conn) do
    case conn.assigns[:raw_body] do
      raw when is_binary(raw) ->
        {:ok, raw, conn}

      _other ->
        case Plug.Conn.read_body(conn) do
          {:ok, body, updated_conn} -> {:ok, body, updated_conn}
          {:error, reason} -> {:error, reason}
        end
    end
  end

  @spec get_signature(Plug.Conn.t(), String.t()) :: String.t() | nil
  defp get_signature(conn, header) do
    conn
    |> Plug.Conn.get_req_header(header)
    |> List.first()
  end

  @spec send_json(Plug.Conn.t(), 200 | 400 | 401 | 500, map()) :: Plug.Conn.t()
  defp send_json(conn, status, body) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(status, Jason.encode!(body))
    |> Plug.Conn.halt()
  end
end

defmodule Solaris.Webhooks.Plug.BodyReader do
  @moduledoc """
  Custom `Plug.Parsers` body reader that caches the raw request body.

  Required for webhook signature verification — the HMAC must be computed
  over the raw bytes, before any JSON parsing.

  ## Usage

  In your `endpoint.ex`:

      plug Plug.Parsers,
        parsers: [:json],
        json_decoder: Jason,
        body_reader: {Solaris.Webhooks.Plug.BodyReader, :read_body, []}
  """

  @doc "Reads the request body and caches it in `conn.assigns.raw_body`."
  @spec read_body(Plug.Conn.t(), keyword()) ::
          {:ok, binary(), Plug.Conn.t()} | {:more, binary(), Plug.Conn.t()}
  def read_body(conn, opts) do
    {:ok, body, conn} = Plug.Conn.read_body(conn, opts)
    conn = Plug.Conn.assign(conn, :raw_body, body)
    {:ok, body, conn}
  end
end
