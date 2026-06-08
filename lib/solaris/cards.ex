defmodule Solaris.Cards do
  @moduledoc """
  Card issuance, lifecycle management, tokenization (Apple Pay / Google Pay),
  and 3D Secure (3DS) flows.

  ## Card Types

  - `"VIRTUAL_VISA_BUSINESS_DEBIT"` — Virtual business debit
  - `"VIRTUAL_VISA_CREDIT"` — Virtual credit card
  - `"PHYSICAL_VISA_BUSINESS_DEBIT"` — Physical business debit
  - Etc. (see Solaris docs for full list)

  ## Card Lifecycle

  ```
  PROCESSING → INACTIVE → ACTIVE → BLOCKED → CLOSED
                                 ↘ LOST/STOLEN → CLOSED
  ```

  ## 3DS Flow

  1. Card transaction triggers `SCA_CHALLENGE` webhook
  2. Authenticate via device signing or SMS OTP
  3. Authorize or decline the challenge

  ## Tokenization

  For Apple Pay / Google Pay, use the tokenization endpoints to
  provision payment tokens for mobile wallets.
  """

  alias Solaris.{Client, Error, Pagination}

  # ── Card Issuance ──────────────────────────────────────────────────────────

  @doc """
  Issues a new card for a person.

  ## Examples

      {:ok, card} = Solaris.Cards.create_person_card("cper_123", "cacc_456", %{
        type: "VIRTUAL_VISA_BUSINESS_DEBIT",
        line_1: "Jane Doe"
      })
  """
  @spec create_person_card(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_person_card(person_id, account_id, attrs, opts \\ []) do
    Client.post("/v1/persons/#{person_id}/accounts/#{account_id}/cards", attrs, opts)
  end

  @doc "Lists all cards for a person's account."
  @spec list_person_cards(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def list_person_cards(person_id, account_id, opts \\ []) do
    query = Pagination.to_query(opts)
    url = "/v1/persons/#{person_id}/accounts/#{account_id}/cards"
    Client.get(url, Keyword.put(opts, :query, query))
  end

  @doc "Retrieves a specific card for a person."
  @spec get_person_card(String.t(), String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_person_card(person_id, account_id, card_id, opts \\ []) do
    Client.get("/v1/persons/#{person_id}/accounts/#{account_id}/cards/#{card_id}", opts)
  end

  @doc "Issues a card for a business account."
  @spec create_business_card(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_business_card(business_id, account_id, attrs, opts \\ []) do
    Client.post("/v1/businesses/#{business_id}/accounts/#{account_id}/cards", attrs, opts)
  end

  @doc "Lists all cards for a business account."
  @spec list_business_cards(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def list_business_cards(business_id, account_id, opts \\ []) do
    query = Pagination.to_query(opts)
    url = "/v1/businesses/#{business_id}/accounts/#{account_id}/cards"
    Client.get(url, Keyword.put(opts, :query, query))
  end

  # ── Card Lifecycle ─────────────────────────────────────────────────────────

  @doc "Activates a card."
  @spec activate(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def activate(card_id, opts \\ []) do
    Client.post("/v1/cards/#{card_id}/activate", %{}, opts)
  end

  @doc "Blocks a card (temporary)."
  @spec block(String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def block(card_id, attrs \\ %{}, opts \\ []) do
    Client.post("/v1/cards/#{card_id}/block", attrs, opts)
  end

  @doc "Unblocks a previously blocked card."
  @spec unblock(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def unblock(card_id, opts \\ []) do
    Client.post("/v1/cards/#{card_id}/unblock", %{}, opts)
  end

  @doc "Reports a card as lost."
  @spec report_lost(String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def report_lost(card_id, attrs \\ %{}, opts \\ []) do
    Client.post("/v1/cards/#{card_id}/report_lost", attrs, opts)
  end

  @doc "Reports a card as stolen."
  @spec report_stolen(String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def report_stolen(card_id, attrs \\ %{}, opts \\ []) do
    Client.post("/v1/cards/#{card_id}/report_stolen", attrs, opts)
  end

  @doc "Closes/terminates a card permanently."
  @spec close(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def close(card_id, opts \\ []) do
    Client.post("/v1/cards/#{card_id}/close", %{}, opts)
  end

  @doc "Updates card attributes (e.g., line_1 name)."
  @spec update(String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def update(card_id, attrs, opts \\ []) do
    Client.patch("/v1/cards/#{card_id}", attrs, opts)
  end

  @doc "Changes the PIN of a card."
  @spec change_pin(String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def change_pin(card_id, attrs, opts \\ []) do
    Client.post("/v1/cards/#{card_id}/change_pin", attrs, opts)
  end

  # ── Card Limits ────────────────────────────────────────────────────────────

  @doc "Retrieves spending limits for a card."
  @spec get_limits(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get_limits(card_id, opts \\ []) do
    Client.get("/v1/cards/#{card_id}/limits", opts)
  end

  @doc "Updates spending limits for a card."
  @spec update_limits(String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def update_limits(card_id, attrs, opts \\ []) do
    Client.put("/v1/cards/#{card_id}/limits", attrs, opts)
  end

  # ── Card Authorizations (3DS) ──────────────────────────────────────────────

  @doc """
  Retrieves a pending 3DS challenge for a card authorization.

  Usually triggered after receiving `SCA_CHALLENGE` webhook.
  """
  @spec get_authorization(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get_authorization(authorization_id, opts \\ []) do
    Client.get("/v1/card_authorizations/#{authorization_id}", opts)
  end

  @doc """
  Authorizes (approves) a 3DS card authorization challenge.

  ## Examples

      {:ok, auth} = Solaris.Cards.authorize_challenge(authorization_id, %{
        response: "accepted"
      })
  """
  @spec authorize_challenge(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def authorize_challenge(authorization_id, attrs, opts \\ []) do
    Client.post("/v1/card_authorizations/#{authorization_id}/authorize", attrs, opts)
  end

  @doc "Declines a 3DS card authorization challenge."
  @spec decline_challenge(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def decline_challenge(authorization_id, attrs \\ %{}, opts \\ []) do
    Client.post("/v1/card_authorizations/#{authorization_id}/decline", attrs, opts)
  end

  # ── Tokenization (Apple Pay / Google Pay) ─────────────────────────────────

  @doc """
  Initiates card tokenization for Apple Pay or Google Pay.

  ## Examples

      {:ok, token} = Solaris.Cards.create_token(card_id, %{
        wallet_type: "APPLE_PAY",
        nonce: "...",
        nonce_signature: "..."
      })
  """
  @spec create_token(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_token(card_id, attrs, opts \\ []) do
    Client.post("/v1/cards/#{card_id}/tokens", attrs, opts)
  end

  @doc "Lists tokenization records for a card."
  @spec list_tokens(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_tokens(card_id, opts \\ []) do
    Client.get("/v1/cards/#{card_id}/tokens", opts)
  end

  @doc "Retrieves a specific token for a card."
  @spec get_token(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_token(card_id, token_id, opts \\ []) do
    Client.get("/v1/cards/#{card_id}/tokens/#{token_id}", opts)
  end

  @doc "Suspends a card token (e.g. when device is lost)."
  @spec suspend_token(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def suspend_token(card_id, token_id, opts \\ []) do
    Client.post("/v1/cards/#{card_id}/tokens/#{token_id}/suspend", %{}, opts)
  end

  @doc "Resumes a suspended card token."
  @spec resume_token(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def resume_token(card_id, token_id, opts \\ []) do
    Client.post("/v1/cards/#{card_id}/tokens/#{token_id}/resume", %{}, opts)
  end

  @doc "Deletes (revokes) a card token."
  @spec delete_token(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def delete_token(card_id, token_id, opts \\ []) do
    Client.delete("/v1/cards/#{card_id}/tokens/#{token_id}", opts)
  end

  # ── Credit Cards ───────────────────────────────────────────────────────────

  @doc """
  Applies for a business credit card.

  Monitor `CREDIT_CARD_APPLICATION` webhook for status changes.
  """
  @spec create_credit_card_application(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_credit_card_application(business_id, attrs, opts \\ []) do
    Client.post("/v1/businesses/#{business_id}/credit_card_applications", attrs, opts)
  end

  @doc "Retrieves a credit card application status."
  @spec get_credit_card_application(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_credit_card_application(business_id, application_id, opts \\ []) do
    Client.get("/v1/businesses/#{business_id}/credit_card_applications/#{application_id}", opts)
  end

  # ── Sandbox Test Helpers ───────────────────────────────────────────────────

  @doc """
  **Sandbox only.** Simulates a card authorization (3DS flow).

  Triggers `SCA_CHALLENGE` webhook so you can test the full 3DS flow.
  """
  @spec sandbox_simulate_authorization(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def sandbox_simulate_authorization(card_id, attrs, opts \\ []) do
    guard_sandbox!()
    Client.post("/v1/cards/#{card_id}/test_authorization", attrs, opts)
  end

  @doc """
  **Sandbox only.** Simulates a card settlement.
  """
  @spec sandbox_simulate_settlement(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def sandbox_simulate_settlement(authorization_id, attrs \\ %{}, opts \\ []) do
    guard_sandbox!()
    Client.post("/v1/card_authorizations/#{authorization_id}/test_settlement", attrs, opts)
  end

  @doc """
  **Sandbox only.** Simulates card authorization expiry.
  """
  @spec sandbox_simulate_expiry(String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def sandbox_simulate_expiry(authorization_id, opts \\ []) do
    guard_sandbox!()
    Client.post("/v1/card_authorizations/#{authorization_id}/test_expiry", %{}, opts)
  end

  defp guard_sandbox! do
    if Solaris.Config.environment() == :production do
      raise ArgumentError, "This endpoint is only available in the Sandbox environment"
    end
  end
end
