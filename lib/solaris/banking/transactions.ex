defmodule Solaris.Banking.Transactions do
  @moduledoc """
  Transaction operations beyond SEPA: cash operations (Viacash),
  instant top-ups, intra-customer transfers, prepaid accounts,
  partner remittances, reference account payouts, and transfer requests.
  """

  alias Solaris.{Client, Error, Pagination}

  # ── Cash Operations (Viacash) ──────────────────────────────────────────────

  @doc """
  Creates a cash operation barcode for in/out at Viacash retailers.

  - Requires a change request
  - Only one active operation per type per person
  - `operation_type`: `"CASH_IN"` | `"CASH_OUT"`

  ## Examples

      {:ok, op} = Solaris.Banking.Transactions.create_cash_operation("cacc_123", %{
        operation_type: "CASH_IN",
        amount: 50_000,
        currency: "EUR"
      })
  """
  @spec create_cash_operation(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_cash_operation(account_id, attrs, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/cash_operations", attrs, opts)
  end

  @doc "Retrieves a specific cash operation."
  @spec get_cash_operation(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_cash_operation(account_id, operation_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/cash_operations/#{operation_id}", opts)
  end

  @doc "Lists cash operations for an account."
  @spec list_cash_operations(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_cash_operations(account_id, opts \\ []) do
    query = Pagination.to_query(opts)
    Client.get("/v1/accounts/#{account_id}/cash_operations", Keyword.put(opts, :query, query))
  end

  @doc """
  Cancels a cash operation. Only possible for PENDING or CREATED status.
  Triggers `CASH_OPERATION_STATUS_CHANGED` webhook.
  """
  @spec cancel_cash_operation(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def cancel_cash_operation(account_id, operation_id, opts \\ []) do
    Client.delete("/v1/accounts/#{account_id}/cash_operations/#{operation_id}", opts)
  end

  @doc """
  **Sandbox only.** Manually sets a cash operation status for testing.

  `status`: `"PAID"` | `"CANCELED"` | `"EXPIRED"`
  """
  @spec sandbox_set_cash_operation_status(String.t(), String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def sandbox_set_cash_operation_status(account_id, operation_id, status, opts \\ []) do
    guard_sandbox!()

    Client.patch(
      "/v1/accounts/#{account_id}/cash_operations/#{operation_id}",
      %{status: status},
      opts
    )
  end

  # ── Instant Top-Ups (card-based funding) ────────────────────────────────────

  @doc """
  Creates an instant top-up via card acquirer (e.g. Stripe).

  Returns a `client_secret` for use with Stripe PaymentIntent.

  ## Examples

      {:ok, top_up} = Solaris.Banking.Transactions.create_instant_top_up("cacc_123", %{
        amount: 10_000,
        currency: "EUR",
        payment_method_id: "pm_card_visa"
      })

      # Use top_up["client_secret"] with Stripe.js to confirm
  """
  @spec create_instant_top_up(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_instant_top_up(account_id, attrs, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/instant_top_ups", attrs, opts)
  end

  @doc "Lists instant top-ups for an account."
  @spec list_instant_top_ups(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_instant_top_ups(account_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/instant_top_ups", opts)
  end

  @doc "Retrieves a specific instant top-up."
  @spec get_instant_top_up(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_instant_top_up(account_id, top_up_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/instant_top_ups/#{top_up_id}", opts)
  end

  @doc "Cancels an instant top-up."
  @spec cancel_instant_top_up(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def cancel_instant_top_up(account_id, top_up_id, opts \\ []) do
    Client.delete("/v1/accounts/#{account_id}/instant_top_ups/#{top_up_id}", opts)
  end

  @doc "Lists saved instant top-up payment methods for a person."
  @spec list_top_up_payment_methods(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_top_up_payment_methods(person_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/instant_top_up_payment_methods", opts)
  end

  @doc "Deletes a stored top-up payment method."
  @spec delete_top_up_payment_method(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def delete_top_up_payment_method(person_id, method_id, opts \\ []) do
    Client.delete("/v1/persons/#{person_id}/instant_top_up_payment_methods/#{method_id}", opts)
  end

  # ── Intra-Customer Transfers ───────────────────────────────────────────────

  @doc """
  Transfers funds between a person's main and sub-account.
  Does not require a change request.

  ## Examples

      {:ok, tx} = Solaris.Banking.Transactions.create_intra_customer_transfer(%{
        sender_account_id: "cacc_main",
        receiver_account_id: "cacc_sub",
        amount: 5_000,
        currency: "EUR",
        reference: "Internal move"
      })
  """
  @spec create_intra_customer_transfer(map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_intra_customer_transfer(attrs, opts \\ []) do
    Client.post("/v1/intra_customer_transfers", attrs, opts)
  end

  # ── Partner Remittances ────────────────────────────────────────────────────

  @doc """
  Creates a partner remittance (requires change request).

  ## Examples

      {:ok, remittance} = Solaris.Banking.Transactions.create_partner_remittance(%{
        account_id: "cacc_123",
        amount: 10_000,
        currency: "EUR",
        description: "Payout"
      })
  """
  @spec create_partner_remittance(map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_partner_remittance(attrs, opts \\ []) do
    Client.post("/v1/partner_remittances", attrs, opts)
  end

  @doc "Retrieves a partner remittance."
  @spec get_partner_remittance(String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_partner_remittance(remittance_id, opts \\ []) do
    Client.get("/v1/partner_remittances/#{remittance_id}", opts)
  end

  @doc "Lists all partner remittances."
  @spec list_partner_remittances(keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_partner_remittances(opts \\ []) do
    Client.get("/v1/partner_remittances", opts)
  end

  @doc """
  Refunds a partner remittance. Status must be COMPLETED.
  Triggers a BOOKING webhook on success.
  """
  @spec refund_partner_remittance(String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def refund_partner_remittance(remittance_id, opts \\ []) do
    Client.post("/v1/partner_remittances/#{remittance_id}/refund", %{}, opts)
  end

  # ── Reference Account Payouts ──────────────────────────────────────────────

  @doc """
  Initiates a payout to a person's reference account.
  Requires a change request / 2FA.

  ## Examples

      {:ok, payout} = Solaris.Banking.Transactions.create_person_reference_payout(
        "cper_123",
        "cacc_456",
        %{
          amount: 20_000,
          currency: "EUR",
          reference: "Withdrawal"
        }
      )
  """
  @spec create_person_reference_payout(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_person_reference_payout(person_id, account_id, attrs, opts \\ []) do
    Client.post(
      "/v1/persons/#{person_id}/accounts/#{account_id}/transactions/reference_account_payout",
      attrs,
      opts
    )
  end

  @doc "Initiates a payout to a business's reference account."
  @spec create_business_reference_payout(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_business_reference_payout(business_id, account_id, attrs, opts \\ []) do
    Client.post(
      "/v1/businesses/#{business_id}/accounts/#{account_id}/transactions/reference_account_payout",
      attrs,
      opts
    )
  end

  @doc "Initiates a reference account payout by account ID (generic)."
  @spec create_reference_payout(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_reference_payout(account_id, attrs, opts \\ []) do
    Client.post(
      "/v1/accounts/#{account_id}/transactions/reference_account_payout",
      attrs,
      opts
    )
  end

  # ── Transfer Requests ──────────────────────────────────────────────────────

  @doc """
  Creates a reservation and transfer request atomically.

  ## Examples

      {:ok, request} = Solaris.Banking.Transactions.create_transfer_request(%{
        account_id: "cacc_123",
        amount: 10_000,
        currency: "EUR"
      })
  """
  @spec create_transfer_request(map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_transfer_request(attrs, opts \\ []) do
    Client.post("/v1/transfer_requests", attrs, opts)
  end

  @doc """
  Executes a transfer request (can be partial; remaining amount stays reserved).
  """
  @spec execute_transfer_request(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def execute_transfer_request(request_id, attrs \\ %{}, opts \\ []) do
    Client.post("/v1/transfer_requests/#{request_id}/execute", attrs, opts)
  end

  @doc "Resolves (releases) a transfer request reservation."
  @spec resolve_transfer_request(String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def resolve_transfer_request(request_id, opts \\ []) do
    Client.post("/v1/transfer_requests/#{request_id}/resolve", %{}, opts)
  end

  # ── Prepaid Accounts ───────────────────────────────────────────────────────

  @doc "Tops up a prepaid card from a pooling account."
  @spec prepaid_top_up(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def prepaid_top_up(account_id, attrs, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/transactions/prepaid_top_up", attrs, opts)
  end

  @doc "Pays out from a prepaid card."
  @spec prepaid_pay_out(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def prepaid_pay_out(account_id, attrs, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/transactions/prepaid_pay_out", attrs, opts)
  end

  @doc "Transfers between EMONEY_PREPAID_POOLING and EMONEY_PARKING accounts."
  @spec prepaid_transfer(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def prepaid_transfer(account_id, attrs, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/transactions/prepaid_transfer", attrs, opts)
  end

  # ── Clearing Transactions ──────────────────────────────────────────────────

  @doc "Lists clearing profiles."
  @spec list_clearing_profiles(keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_clearing_profiles(opts \\ []) do
    Client.get("/v1/clearing_profiles", opts)
  end

  @doc "Creates a credit clearing transaction."
  @spec create_clearing_credit(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_clearing_credit(account_id, attrs, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/transactions/clearing_credit", attrs, opts)
  end

  @doc "Creates a debit clearing transaction."
  @spec create_clearing_debit(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_clearing_debit(account_id, attrs, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/transactions/clearing_debit", attrs, opts)
  end

  # ── Private ────────────────────────────────────────────────────────────────

  defp guard_sandbox! do
    if Solaris.Config.environment() == :production do
      raise ArgumentError, "This endpoint is only available in the Sandbox environment"
    end
  end
end
