defmodule Solaris.Banking.Accounts do
  @moduledoc """
  Account management for persons and businesses.

  Covers: account CRUD, balances, bookings, reservations, seizures,
  bank statements, trusted IBANs, virtual IBANs, fee collection,
  savings accounts (Tagesgeld), and IBAN validation.
  """

  alias Solaris.{Client, Error, Pagination}

  # ── Generic Account Endpoints ──────────────────────────────────────────────

  @doc "Lists all accounts across the partner."
  @spec list(keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list(opts \\ []) do
    query = Pagination.to_query(opts)
    Client.get("/v1/accounts", Keyword.put(opts, :query, query))
  end

  @doc "Retrieves a specific account by ID."
  @spec get(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get(account_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}", opts)
  end

  @doc """
  Retrieves the balance for an account.

  Returns both `balance` (booked) and `available_balance` (after reservations).

  ## Examples

      {:ok, %{"balance" => bal, "available_balance" => avail}} =
        Solaris.Banking.Accounts.get_balance("cacc_123")

      IO.puts("Available: \#{avail["amount"]} \#{avail["currency"]}")
  """
  @spec get_balance(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get_balance(account_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/balance", opts)
  end

  @doc """
  Returns the average daily balance for an account over a date range.

  Range can be up to 1 year. Future dates use the latest known balance.

  ## Examples

      {:ok, result} = Solaris.Banking.Accounts.get_average_daily_balance("cacc_123",
        from: "2024-01-01", to: "2024-12-31"
      )
  """
  @spec get_average_daily_balance(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get_average_daily_balance(account_id, opts \\ []) do
    query = Keyword.take(opts, [:from, :to])

    Client.get(
      "/v1/accounts/#{account_id}/average_daily_balance",
      Keyword.put(opts, :query, query)
    )
  end

  @doc """
  Lists all bookings for an account.

  ## Options

  - `:from_booking_date` — Filter from date (ISO 8601)
  - `:to_booking_date` — Filter to date
  - `:transaction_type` — Filter by type
  - `:page`, `:per_page`, `:after`, `:before`
  """
  @spec list_bookings(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list_bookings(account_id, opts \\ []) do
    query =
      Pagination.to_query(opts) ++
        Keyword.take(opts, [:from_booking_date, :to_booking_date, :transaction_type])

    Client.get("/v1/accounts/#{account_id}/bookings", Keyword.put(opts, :query, query))
  end

  @doc "Streams all bookings for an account across all pages."
  @spec stream_bookings(String.t(), keyword()) :: Enumerable.t()
  def stream_bookings(account_id, opts \\ []) do
    Pagination.stream(fn cursor ->
      fetch_bookings_page(account_id, Keyword.merge(opts, after: cursor))
    end)
  end

  @spec fetch_bookings_page(String.t(), keyword()) ::
          {:ok, Pagination.t()} | {:error, Error.t()}
  defp fetch_bookings_page(account_id, opts) do
    case list_bookings(account_id, opts) do
      {:ok, page} -> {:ok, Pagination.from_response(page)}
      {:error, _reason} = err -> err
    end
  end

  @doc "Lists rejected/returned incoming transactions for an account."
  @spec list_rejected_incoming_transactions(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_rejected_incoming_transactions(account_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/rejected_incoming_transactions", opts)
  end

  @doc """
  Lists outstanding reservations for an account.

  Use API version `2022-07-18` for the new reservation format:

      Solaris.Banking.Accounts.list_reservations("cacc_123", api_version: "2022-07-18")
  """
  @spec list_reservations(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list_reservations(account_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/reservations", opts)
  end

  @doc "Lists seizures for an account. Amount reflects total, not outstanding."
  @spec list_seizures(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_seizures(account_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/seizures", opts)
  end

  # ── Person Accounts ────────────────────────────────────────────────────────

  @doc "Lists all accounts for a person."
  @spec list_person_accounts(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_person_accounts(person_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/accounts", opts)
  end

  @doc "Retrieves a specific account for a person."
  @spec get_person_account(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_person_account(person_id, account_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/accounts/#{account_id}", opts)
  end

  @doc "Updates a person's account."
  @spec update_person_account(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def update_person_account(person_id, account_id, attrs, opts \\ []) do
    Client.patch("/v1/persons/#{person_id}/accounts/#{account_id}", attrs, opts)
  end

  # ── Business Accounts ──────────────────────────────────────────────────────

  @doc "Lists all accounts for a business."
  @spec list_business_accounts(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_business_accounts(business_id, opts \\ []) do
    Client.get("/v1/businesses/#{business_id}/accounts", opts)
  end

  @doc "Retrieves a specific account for a business."
  @spec get_business_account(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_business_account(business_id, account_id, opts \\ []) do
    Client.get("/v1/businesses/#{business_id}/accounts/#{account_id}", opts)
  end

  # ── Account Closure Requests ───────────────────────────────────────────────

  @doc "Creates an account closure request."
  @spec create_closure_request(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_closure_request(account_id, attrs \\ %{}, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/closure_requests", attrs, opts)
  end

  @doc "Lists all closure requests."
  @spec list_closure_requests(keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_closure_requests(opts \\ []) do
    Client.get("/v1/account_closure_requests", opts)
  end

  @doc "Retrieves a specific closure request."
  @spec get_closure_request(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get_closure_request(request_id, opts \\ []) do
    Client.get("/v1/account_closure_requests/#{request_id}", opts)
  end

  # ── Reference Accounts ─────────────────────────────────────────────────────

  @doc """
  Adds a reference account (external IBAN) to a person's account.

  A signed SDD mandate must exist before adding a reference account.

  ## Examples

      {:ok, ref} = Solaris.Banking.Accounts.create_person_reference_account(
        "cper_123",
        "cacc_456",
        %{iban: "DE89370400440532013000", name: "Max Mustermann"}
      )
  """
  @spec create_person_reference_account(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_person_reference_account(person_id, account_id, attrs, opts \\ []) do
    Client.post("/v1/persons/#{person_id}/accounts/#{account_id}/reference_accounts", attrs, opts)
  end

  @doc "Lists reference accounts for a person's account."
  @spec list_person_reference_accounts(String.t(), String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_person_reference_accounts(person_id, account_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/accounts/#{account_id}/reference_accounts", opts)
  end

  @doc "Creates a reference account for a business."
  @spec create_business_reference_account(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_business_reference_account(business_id, account_id, attrs, opts \\ []) do
    url = "/v1/businesses/#{business_id}/accounts/#{account_id}/reference_accounts"
    Client.post(url, attrs, opts)
  end

  @doc "Lists reference accounts for a business account."
  @spec list_business_reference_accounts(String.t(), String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_business_reference_accounts(business_id, account_id, opts \\ []) do
    Client.get("/v1/businesses/#{business_id}/accounts/#{account_id}/reference_accounts", opts)
  end

  # ── Fee Collection ─────────────────────────────────────────────────────────

  @doc """
  Debits a fee from a customer's account. Solaris pays out to partner monthly.

  ## Examples

      {:ok, fee} = Solaris.Banking.Accounts.create_fee("cacc_123", %{
        amount: 299,
        currency: "EUR",
        note: "Monthly subscription fee"
      })
  """
  @spec create_fee(String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def create_fee(account_id, attrs, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/transactions/fees", attrs, opts)
  end

  @doc "Lists fee transactions for an account."
  @spec list_fees(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_fees(account_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/transactions/fees", opts)
  end

  # ── Bank Statements ────────────────────────────────────────────────────────

  @doc """
  Generates a bank statement for a date range (idempotent by range).

  ## Examples

      {:ok, statement} = Solaris.Banking.Accounts.create_bank_statement("cacc_123", %{
        from_date: "2024-01-01",
        to_date: "2024-01-31"
      })
  """
  @spec create_bank_statement(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_bank_statement(account_id, attrs, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/bank_statements", attrs, opts)
  end

  @doc "Lists bank statements for an account."
  @spec list_bank_statements(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_bank_statements(account_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/bank_statements", opts)
  end

  @doc "Lists bookings within a specific bank statement."
  @spec list_bank_statement_bookings(String.t(), String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_bank_statement_bookings(account_id, statement_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/bank_statements/#{statement_id}/bookings", opts)
  end

  # ── Statements of Account ──────────────────────────────────────────────────

  @doc """
  Creates a statement of account.

  ## Examples

      {:ok, statement} = Solaris.Banking.Accounts.create_account_statement("cacc_123", %{
        interval: "monthly",
        year: 2024,
        period: 1
      })
  """
  @spec create_account_statement(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_account_statement(account_id, attrs, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/statements_of_account", attrs, opts)
  end

  # ── Trusted IBANs ──────────────────────────────────────────────────────────

  @doc """
  Adds a trusted IBAN to an account.

  Trusted IBANs bypass 2FA for transfers. Triggers a change request.

  ## Examples

      {:ok, result} = Solaris.Banking.Accounts.add_trusted_iban("cacc_123",
        "DE89370400440532013000",
        name: "Max Mustermann"
      )
  """
  @spec add_trusted_iban(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def add_trusted_iban(account_id, iban, opts \\ []) do
    attrs = %{iban: iban, name: Keyword.get(opts, :name)}
    Client.post("/v1/accounts/#{account_id}/trusted_ibans", attrs, opts)
  end

  @doc "Lists trusted IBANs for an account."
  @spec list_trusted_ibans(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_trusted_ibans(account_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/trusted_ibans", opts)
  end

  @doc "Deletes a trusted IBAN (triggers change request)."
  @spec delete_trusted_iban(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def delete_trusted_iban(account_id, iban_id, opts \\ []) do
    Client.delete("/v1/accounts/#{account_id}/trusted_ibans/#{iban_id}", opts)
  end

  # ── Virtual IBANs ──────────────────────────────────────────────────────────

  @doc "Creates a virtual IBAN for an account."
  @spec create_virtual_iban(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_virtual_iban(account_id, attrs \\ %{}, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/virtual_ibans", attrs, opts)
  end

  @doc "Lists virtual IBANs for an account."
  @spec list_virtual_ibans(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_virtual_ibans(account_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/virtual_ibans", opts)
  end

  @doc "Enables a virtual IBAN."
  @spec enable_virtual_iban(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def enable_virtual_iban(account_id, virtual_iban_id, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/virtual_ibans/#{virtual_iban_id}/enable", %{}, opts)
  end

  @doc "Disables a virtual IBAN."
  @spec disable_virtual_iban(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def disable_virtual_iban(account_id, virtual_iban_id, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/virtual_ibans/#{virtual_iban_id}/disable", %{}, opts)
  end

  # ── IBAN Validation ────────────────────────────────────────────────────────

  @doc """
  Validates an IBAN and returns associated bank details.

  ## Examples

      {:ok, result} = Solaris.Banking.Accounts.validate_iban("DE89370400440532013000")
      IO.inspect(result["bank_name"])
  """
  @spec validate_iban(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def validate_iban(iban, opts \\ []) do
    Client.post("/v1/iban_lookups", %{iban: iban}, opts)
  end

  # ── Messages ───────────────────────────────────────────────────────────────

  @doc "Lists messages for a person."
  @spec list_person_messages(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_person_messages(person_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/messages", opts)
  end

  @doc "Retrieves a specific message for a person."
  @spec get_person_message(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_person_message(person_id, message_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/messages/#{message_id}", opts)
  end

  # ── Savings Accounts (Tagesgeld) ───────────────────────────────────────────

  @doc """
  Maps a savings account to a main current account.

  This removes the credit block on the savings account and registers
  it with the tax service.

  ## Examples

      {:ok, mapping} = Solaris.Banking.Accounts.map_savings_account(
        "cacc_main_123",
        "cacc_savings_456"
      )
  """
  @spec map_savings_account(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def map_savings_account(main_account_id, savings_account_id, opts \\ []) do
    Client.post(
      "/v1/accounts/#{main_account_id}/savings_accounts",
      %{
        savings_account_id: savings_account_id
      },
      opts
    )
  end

  @doc """
  Transfers funds from current account to savings account (pay-in).

  ## Examples

      {:ok, tx} = Solaris.Banking.Accounts.savings_pay_in(
        "cacc_main_123",
        "cacc_savings_456",
        %{amount: 10_000_00, currency: "EUR"}
      )
  """
  @spec savings_pay_in(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def savings_pay_in(main_account_id, savings_account_id, attrs, opts \\ []) do
    Client.post(
      "/v1/accounts/#{main_account_id}/savings_accounts/#{savings_account_id}/pay_in",
      attrs,
      opts
    )
  end

  @doc """
  Transfers funds from savings account back to current account (pay-out).
  """
  @spec savings_pay_out(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def savings_pay_out(main_account_id, savings_account_id, attrs, opts \\ []) do
    Client.post(
      "/v1/accounts/#{main_account_id}/savings_accounts/#{savings_account_id}/pay_out",
      attrs,
      opts
    )
  end

  # ── Tax Exemption Orders ───────────────────────────────────────────────────

  @doc """
  Creates a tax exemption order (Freistellungsauftrag) for a person.

  ## Examples

      {:ok, exemption} = Solaris.Banking.Accounts.create_tax_exemption(
        "cper_123",
        %{
          amount_cents: 100_100,
          valid_from: "2024-01-01",
          valid_until: "2024-12-31"
        }
      )
  """
  @spec create_tax_exemption(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_tax_exemption(person_id, attrs, opts \\ []) do
    Client.post("/v1/persons/#{person_id}/tax_exemptions", attrs, opts)
  end

  @doc "Retrieves the current tax exemption for a person."
  @spec get_tax_exemption(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_tax_exemption(person_id, exemption_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/tax_exemptions/#{exemption_id}", opts)
  end

  @doc "Updates a tax exemption."
  @spec update_tax_exemption(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def update_tax_exemption(person_id, exemption_id, attrs, opts \\ []) do
    Client.patch("/v1/persons/#{person_id}/tax_exemptions/#{exemption_id}", attrs, opts)
  end

  @doc "Closes a tax exemption order."
  @spec close_tax_exemption(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def close_tax_exemption(person_id, exemption_id, opts \\ []) do
    Client.post("/v1/persons/#{person_id}/tax_exemptions/#{exemption_id}/close", %{}, opts)
  end

  @doc "Requests utilization data asynchronously (triggers TAX_EXEMPTION_UTILIZATION webhook)."
  @spec request_tax_exemption_utilization(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def request_tax_exemption_utilization(person_id, exemption_id, opts \\ []) do
    Client.post(
      "/v1/persons/#{person_id}/tax_exemptions/#{exemption_id}/utilization",
      %{},
      opts
    )
  end

  # ── Fee Summary Statements ─────────────────────────────────────────────────

  @doc """
  Creates an on-demand fee summary statement for an account.

  Triggers the `POSTBOX_ITEM_CREATED` webhook when the statement is ready.

  ## Examples

      {:ok, statement} = Solaris.Banking.Accounts.create_fee_summary_statement("cacc_123", %{
        year: 2024
      })
  """
  @spec create_fee_summary_statement(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_fee_summary_statement(account_id, attrs \\ %{}, opts \\ []) do
    Client.post("/v1/accounts/#{account_id}/fee_summary_statements", attrs, opts)
  end

  @doc "Lists fee summary statements for an account."
  @spec list_fee_summary_statements(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_fee_summary_statements(account_id, opts \\ []) do
    Client.get("/v1/accounts/#{account_id}/fee_summary_statements", opts)
  end

  # ── Interest Details ──────────────────────────────────────────────────────

  @doc """
  Returns interest details for a person's savings account.

  Includes accrued interest, interest rate history, and next payment date.

  ## Examples

      {:ok, interest} = Solaris.Banking.Accounts.get_person_interest_details(
        "cper_123",
        "cacc_456"
      )
  """
  @spec get_person_interest_details(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_person_interest_details(person_id, account_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/accounts/#{account_id}/interest_details", opts)
  end

  @doc """
  Returns interest details for a business savings account.

  ## Examples

      {:ok, interest} = Solaris.Banking.Accounts.get_business_interest_details(
        "cbac_123",
        "cacc_456"
      )
  """
  @spec get_business_interest_details(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_business_interest_details(business_id, account_id, opts \\ []) do
    Client.get("/v1/businesses/#{business_id}/accounts/#{account_id}/interest_details", opts)
  end
end
