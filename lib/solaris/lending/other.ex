defmodule Solaris.Lending.Overdraft do
  @moduledoc """
  Overdraft credit facilities on current accounts.

  Overdraft allows customers to go into negative balance up to an approved limit.
  """

  alias Solaris.{Client, Error}

  @doc "Creates an overdraft application for a person."
  @spec create_application(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_application(person_id, attrs, opts \\ []) do
    Client.post("/v1/persons/#{person_id}/overdraft_applications", attrs, opts)
  end

  @doc "Retrieves an overdraft application."
  @spec get_application(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_application(person_id, application_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/overdraft_applications/#{application_id}", opts)
  end

  @doc "Lists overdraft applications for a person."
  @spec list_applications(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_applications(person_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/overdraft_applications", opts)
  end

  @doc "Retrieves the current overdraft for a person's account."
  @spec get(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get(person_id, account_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/accounts/#{account_id}/overdraft", opts)
  end

  @doc "Activates a granted overdraft on an account."
  @spec activate(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def activate(person_id, account_id, opts \\ []) do
    Client.post("/v1/persons/#{person_id}/accounts/#{account_id}/overdraft/activate", %{}, opts)
  end
end

defmodule Solaris.Lending.Splitpay do
  @moduledoc """
  Splitpay (Buy Now Pay Later) installment plans.

  Allows customers to split eligible purchases into interest-free or
  interest-bearing installments after the fact.
  """

  alias Solaris.{Client, Error}

  @doc "Creates a splitpay plan for a booking."
  @spec create_plan(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_plan(person_id, booking_id, attrs, opts \\ []) do
    Client.post("/v1/persons/#{person_id}/bookings/#{booking_id}/splitpay_plans", attrs, opts)
  end

  @doc "Retrieves a splitpay plan."
  @spec get_plan(String.t(), String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_plan(person_id, booking_id, plan_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/bookings/#{booking_id}/splitpay_plans/#{plan_id}", opts)
  end

  @doc "Lists splitpay plans for a person."
  @spec list_plans(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_plans(person_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/splitpay_plans", opts)
  end

  @doc "Returns eligible bookings for splitpay."
  @spec list_eligible_bookings(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_eligible_bookings(person_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/splitpay_eligible_bookings", opts)
  end

  @doc "Cancels a splitpay plan."
  @spec cancel_plan(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def cancel_plan(person_id, plan_id, opts \\ []) do
    Client.post("/v1/persons/#{person_id}/splitpay_plans/#{plan_id}/cancel", %{}, opts)
  end
end

defmodule Solaris.Lending.AccountSnapshots do
  @moduledoc """
  Account snapshots for credit scoring in loan applications.

  Account snapshots provide Solaris with a 90-day view of a customer's
  account history from their primary bank, enabling automated credit
  scoring decisions.

  ## Flow

  1. Initiate a snapshot session → get a redirect URL
  2. Customer connects their bank via the redirect URL
  3. Receive `ACCOUNT_SNAPSHOT_COMPLETED` webhook
  4. Link the snapshot to a loan application
  """

  alias Solaris.{Client, Error}

  @doc """
  Creates an account snapshot session.

  Returns a URL to redirect the customer to connect their bank account.

  ## Examples

      {:ok, snapshot} = Solaris.Lending.AccountSnapshots.create("cper_123", %{
        redirect_url: "https://yourapp.com/snapshot/callback"
      })

      redirect_to(snapshot["url"])
  """
  @spec create(String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def create(person_id, attrs, opts \\ []) do
    Client.post("/v1/persons/#{person_id}/account_snapshots", attrs, opts)
  end

  @doc "Retrieves an account snapshot."
  @spec get(String.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get(person_id, snapshot_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/account_snapshots/#{snapshot_id}", opts)
  end

  @doc "Lists account snapshots for a person."
  @spec list(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list(person_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/account_snapshots", opts)
  end
end

defmodule Solaris.Lending.TradeFinance do
  @moduledoc """
  Business trade finance: credit line applications, trade creation,
  payback plans, and document management.

  ## Flow

  1. Apply for a trade credit line (manually processed by Solaris)
  2. Attach supporting documents to the application
  3. Once approved, create individual trades against the credit line
  4. Attach invoice and supporting documents to each trade
  5. Add payback plan to trade → triggers payout and sets repayment dates
  6. Attach the business's account to the trade credit line

  ## Webhook

  Monitor `TRADE_FINANCE_APPLICATION` and `TRADE_FINANCE_TRADE` webhooks
  for status changes.
  """

  alias Solaris.{Client, Error}

  @base "/v1/businesses"

  # ── Credit Line Applications ───────────────────────────────────────────────

  @doc """
  Applies for a trade finance credit line for a business.

  Applications are manually reviewed by Solaris.

  ## Examples

      {:ok, application} = Solaris.Lending.TradeFinance.create_application("cbac_123", %{
        requested_credit_limit: 100_000_00,
        currency: "EUR",
        purpose: "SUPPLIER_FINANCING"
      })
  """
  @spec create_application(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_application(business_id, attrs, opts \\ []) do
    Client.post("#{@base}/#{business_id}/trade_finance_applications", attrs, opts)
  end

  @doc "Retrieves a trade finance application."
  @spec get_application(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_application(business_id, application_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/trade_finance_applications/#{application_id}", opts)
  end

  @doc "Attaches pre-uploaded documents to a trade finance application."
  @spec attach_application_document(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def attach_application_document(business_id, application_id, attrs, opts \\ []) do
    Client.post(
      "#{@base}/#{business_id}/trade_finance_applications/#{application_id}/documents",
      attrs,
      opts
    )
  end

  # ── Trade Credit Line Management ───────────────────────────────────────────

  @doc """
  Attaches a business bank account to the trade credit line.

  Must be done before trades can be created.
  """
  @spec attach_account(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def attach_account(business_id, account_id, opts \\ []) do
    Client.patch(
      "#{@base}/#{business_id}/trade_credit_line",
      %{account_id: account_id},
      opts
    )
  end

  # ── Trades ─────────────────────────────────────────────────────────────────

  @doc """
  Creates a trade against the business's approved credit line.

  Requires pre-uploaded documents.

  ## Examples

      {:ok, trade} = Solaris.Lending.TradeFinance.create_trade("cbac_123", %{
        amount: 25_000_00,
        currency: "EUR",
        supplier_name: "Supplier AG",
        invoice_number: "INV-2024-001"
      })
  """
  @spec create_trade(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_trade(business_id, attrs, opts \\ []) do
    Client.post("#{@base}/#{business_id}/trade_credit_line/trades", attrs, opts)
  end

  @doc "Retrieves a specific trade."
  @spec get_trade(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_trade(business_id, trade_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/trade_credit_line/trades/#{trade_id}", opts)
  end

  @doc "Lists all trades for a business."
  @spec list_trades(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_trades(business_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/trade_credit_line/trades", opts)
  end

  @doc """
  Attaches an invoice or supporting documents to a trade.
  """
  @spec attach_trade_document(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def attach_trade_document(business_id, trade_id, attrs, opts \\ []) do
    Client.post(
      "#{@base}/#{business_id}/trade_credit_line/trades/#{trade_id}/documents",
      attrs,
      opts
    )
  end

  @doc """
  Adds a payback plan to a trade.

  Setting the payback plan triggers payout to the supplier and
  establishes repayment dates. This is the final step before disbursement.

  ## Examples

      {:ok, trade} = Solaris.Lending.TradeFinance.set_payback_plan("cbac_123", "ctrd_456", %{
        repayment_date: "2024-03-01",
        disbursement_date: "2024-01-15"
      })
  """
  @spec set_payback_plan(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def set_payback_plan(business_id, trade_id, attrs, opts \\ []) do
    Client.put(
      "#{@base}/#{business_id}/trade_credit_line/trades/#{trade_id}/payback_plan",
      attrs,
      opts
    )
  end
end
