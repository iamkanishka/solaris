defmodule Solaris.Webhooks do
  @moduledoc """
  Webhook signature verification, event parsing, and handler dispatch.

  Solaris sends webhook events as HTTP POST requests to your endpoint.
  Each request includes an HMAC-SHA256 signature header for authenticity
  verification.

  ## Security

  **Always verify webhook signatures** before processing events.
  Use `verify_signature/3` or `verify_and_parse/3` on every incoming request.
  Never process unverified payloads.

  ## Phoenix / Plug Integration

  See `Solaris.Webhooks.Plug` for a drop-in Plug that handles verification,
  parsing, and dispatch automatically.

  ## Manual Integration

      def handle_webhook(conn) do
        # Raw body MUST be read before any JSON parsing middleware
        raw_body = conn.assigns.raw_body
        signature = List.first(Plug.Conn.get_req_header(conn, "solaris-webhook-signature"))

        case Solaris.Webhooks.verify_and_parse(raw_body, signature, webhook_secret()) do
          {:ok, event} ->
            Solaris.Webhooks.dispatch(event, MyApp.SolarisHandler)
            send_resp(conn, 200, "ok")

          {:error, :invalid_signature} ->
            send_resp(conn, 401, "invalid signature")
        end
      end

  ## Event Types

  | Event | Description |
  |-------|-------------|
  | `IDENTIFICATION` | KYC identification status changed |
  | `PERSON_CHANGED` | Person data updated via change request |
  | `BOOKING` | New booking on an account |
  | `SCA_CHALLENGE` | 3DS / SCA challenge requires action |
  | `INSTANT_SEPA_CREDIT_TRANSFER_FAILED` | Instant SCT failed |
  | `CASH_OPERATION_STATUS_CHANGED` | Viacash operation status changed |
  | `CONSUMER_LOAN_APPLICATION` | Loan application status changed |
  | `CREDIT_CARD_APPLICATION` | Credit card application status changed |
  | `BUSINESS_IDENTIFICATION` | Business KYC status changed |
  | `POSTBOX_ITEM_CREATED` | New document in customer postbox |
  | `TAX_EXEMPTION_UTILIZATION` | Tax exemption utilization data ready |
  | `ACCOUNT_SNAPSHOT_COMPLETED` | Account snapshot session completed |
  | `TRADE_FINANCE_APPLICATION` | Trade finance application status changed |
  | `TRADE_FINANCE_TRADE` | Trade status changed |
  | `SIGNING_COMPLETED` | Document signing completed |
  """

  require Logger

  @type event :: %{
          event_type: String.t(),
          delivery_id: String.t(),
          payload: map(),
          received_at: DateTime.t()
        }

  # ── Signature Verification ────────────────────────────────────────────────

  @doc """
  Verifies an HMAC-SHA256 webhook signature using constant-time comparison.

  ## Parameters

  - `raw_body` — Raw request body **bytes** (must not be JSON-decoded first)
  - `signature` — Value of the `solaris-webhook-signature` request header
  - `secret` — Your webhook secret (from the Solaris partner portal)

  ## Returns

  - `:ok` — Signature is valid
  - `{:error, :invalid_signature}` — Signature mismatch
  - `{:error, :missing_signature}` — Header not present or empty

  ## Examples

      case Solaris.Webhooks.verify_signature(raw_body, signature, secret) do
        :ok -> process_event()
        {:error, reason} -> reject(reason)
      end
  """
  @spec verify_signature(binary(), String.t() | nil, String.t()) ::
          :ok | {:error, :invalid_signature | :missing_signature}
  def verify_signature(_raw_body, nil, _secret), do: {:error, :missing_signature}
  def verify_signature(_raw_body, "", _secret), do: {:error, :missing_signature}

  def verify_signature(raw_body, signature, secret) do
    expected =
      :crypto.mac(:hmac, :sha256, secret, raw_body)
      |> Base.encode16(case: :lower)

    if secure_compare(expected, String.downcase(signature)) do
      :ok
    else
      {:error, :invalid_signature}
    end

    # :crypto.mac/4 raises on invalid key types or bad inputs — treat as invalid.
  rescue
    ArgumentError -> {:error, :invalid_signature}
    ErlangError -> {:error, :invalid_signature}
  end

  @doc """
  Verifies the signature and parses the event body in one step.

  Returns a parsed `event` map on success.

  ## Examples

      case Solaris.Webhooks.verify_and_parse(raw_body, signature, secret) do
        {:ok, event} ->
          Solaris.Webhooks.dispatch(event, MyApp.Handler)
        {:error, :invalid_signature} ->
          Logger.warning("Invalid webhook signature received")
      end
  """
  @spec verify_and_parse(binary(), String.t() | nil, String.t()) ::
          {:ok, event()} | {:error, :invalid_signature | :missing_signature | :parse_error}
  def verify_and_parse(raw_body, signature, secret) do
    with :ok <- verify_signature(raw_body, signature, secret) do
      parse_body(raw_body)
    end
  end

  @doc """
  Parses a raw JSON webhook body without signature verification.

  **Warning:** Only use after the signature has already been verified.
  """
  @spec parse_body(binary()) :: {:ok, event()} | {:error, :parse_error}
  def parse_body(raw_body) do
    case Jason.decode(raw_body) do
      {:ok, body} ->
        event = %{
          event_type: Map.get(body, "event", Map.get(body, "event_type", "UNKNOWN")),
          delivery_id: Map.get(body, "delivery_id", ""),
          payload: body,
          received_at: DateTime.utc_now()
        }

        {:ok, event}

      {:error, _reason} ->
        {:error, :parse_error}
    end
  end

  # ── Event Dispatch ────────────────────────────────────────────────────────

  @doc """
  Dispatches a parsed event to a handler implementing `Solaris.Webhooks.Handler`.

  Emits telemetry events on start and completion. Catches handler exceptions
  and logs them rather than propagating — returning `{:error, exception}`.

  ## Examples

      {:ok, event} = Solaris.Webhooks.verify_and_parse(body, sig, secret)
      Solaris.Webhooks.dispatch(event, MyApp.WebhookHandler)
  """
  @spec dispatch(event(), module()) :: :ok | {:ok, term()} | {:error, term()}
  def dispatch(event, handler_module) do
    start_time = System.monotonic_time()
    cfg = Solaris.Config.get()

    :telemetry.execute(
      cfg.telemetry_prefix ++ [:webhook, :received],
      %{system_time: System.system_time()},
      %{event_type: event.event_type, delivery_id: event.delivery_id}
    )

    result =
      try do
        handler_module.handle_event(event.event_type, event.payload, event)
      rescue
        e in RuntimeError ->
          Logger.error("[Solaris.Webhooks] Handler raised RuntimeError: #{e.message}")
          {:error, e}

        e in [ArgumentError, FunctionClauseError, KeyError, UndefinedFunctionError] ->
          err_type = inspect(e.__struct__)
          err_msg = Exception.message(e)
          Logger.error("[Solaris.Webhooks] Handler raised #{err_type}: #{err_msg}")
          {:error, e}
      end

    duration = System.monotonic_time() - start_time
    success = match?(:ok, result) or match?({:ok, _value}, result)

    :telemetry.execute(
      cfg.telemetry_prefix ++ [:webhook, :processed],
      %{duration: duration},
      %{event_type: event.event_type, success: success}
    )

    result
  end

  @doc "Returns all known Solaris webhook event type strings."
  @spec known_event_types() :: [String.t()]
  def known_event_types do
    [
      "IDENTIFICATION",
      "PERSON_CHANGED",
      "BOOKING",
      "SCA_CHALLENGE",
      "INSTANT_SEPA_CREDIT_TRANSFER_FAILED",
      "CASH_OPERATION_STATUS_CHANGED",
      "CONSUMER_LOAN_APPLICATION",
      "CREDIT_CARD_APPLICATION",
      "BUSINESS_IDENTIFICATION",
      "POSTBOX_ITEM_CREATED",
      "TAX_EXEMPTION_UTILIZATION",
      "ACCOUNT_SNAPSHOT_COMPLETED",
      "ACCOUNT_CLOSURE_REQUEST",
      "TRADE_FINANCE_APPLICATION",
      "TRADE_FINANCE_TRADE",
      "SIGNING_COMPLETED",
      "CARD_FRAUD_CASE_PENDING",
      "CARD_FRAUD_CASE_TIMEOUT",
      "OVERDRAFT_APPLICATION",
      "SPLITPAY_PLAN"
    ]
  end

  # ── Private ───────────────────────────────────────────────────────────────

  # Constant-time string comparison to prevent timing attacks.
  # Uses :crypto.hash for comparison instead of Plug.Crypto (which is optional).
  @spec secure_compare(String.t(), String.t()) :: boolean()
  defp secure_compare(a, b) when byte_size(a) != byte_size(b), do: false

  defp secure_compare(a, b) do
    :crypto.hash(:sha256, a) == :crypto.hash(:sha256, b)
  end
end
