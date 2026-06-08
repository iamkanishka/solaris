defmodule Solaris.Lending.Loans do
  @moduledoc """
  Loan servicing: repayment schedules, history, dunning cases.

  See also:
  - `Solaris.Lending.ConsumerLoans` — Application and origination
  - `Solaris.Lending.Overdraft` — Credit facilities on current accounts
  - `Solaris.Lending.TradeFinance` — Business trade credit lines
  """

  alias Solaris.{Client, Error, Pagination}

  # ── Loan Retrieval ─────────────────────────────────────────────────────────

  @doc """
  Lists all loans across all customers.

  ## Options

  - `:page`, `:per_page`, `:after`, `:before`
  - `:status` — filter by loan status
  """
  @spec list(keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list(opts \\ []) do
    query = Pagination.to_query(opts) ++ Keyword.take(opts, [:status])
    Client.get("/v1/loans", Keyword.put(opts, :query, query))
  end

  @doc "Retrieves a specific loan."
  @spec get(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get(loan_id, opts \\ []) do
    Client.get("/v1/loans/#{loan_id}", opts)
  end

  @doc """
  Returns the full repayment schedule for a loan.

  Includes balance, fees, penalties, interest, and installment breakdown.

  ## Examples

      {:ok, schedule} = Solaris.Lending.Loans.get_repayment_schedule("cloan_123")

      Enum.each(schedule["installments"], fn i ->
        IO.puts("Due: \#{i["due_date"]} — \#{i["amount"]["amount"]} \#{i["amount"]["currency"]}")
      end)
  """
  @spec get_repayment_schedule(String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_repayment_schedule(loan_id, opts \\ []) do
    Client.get("/v1/loans/#{loan_id}/repayment_schedule", opts)
  end

  @doc """
  Returns the full repayment history for a loan.

  Includes all past SDD/SCT transactions.
  """
  @spec get_repayment_history(String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_repayment_history(loan_id, opts \\ []) do
    Client.get("/v1/loans/#{loan_id}/repayment_history", opts)
  end

  @doc """
  Returns the active SDD mandate for a credit line.
  """
  @spec get_credit_line_mandate(String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_credit_line_mandate(credit_line_id, opts \\ []) do
    Client.get("/v1/credit_lines/#{credit_line_id}/active_mandate", opts)
  end

  # ── Dunning Cases ──────────────────────────────────────────────────────────

  @doc """
  Lists all dunning cases across all customers.
  """
  @spec list_dunning_cases(keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list_dunning_cases(opts \\ []) do
    query = Pagination.to_query(opts)
    Client.get("/v1/dunning_cases", Keyword.put(opts, :query, query))
  end

  @doc "Retrieves a specific dunning case."
  @spec get_dunning_case(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get_dunning_case(dunning_case_id, opts \\ []) do
    Client.get("/v1/dunning_cases/#{dunning_case_id}", opts)
  end

  @doc "Lists notifications for a dunning case."
  @spec list_dunning_notifications(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_dunning_notifications(dunning_case_id, opts \\ []) do
    Client.get("/v1/dunning_cases/#{dunning_case_id}/notifications", opts)
  end
end
