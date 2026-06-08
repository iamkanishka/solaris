defmodule Solaris.ChangeRequests do
  @moduledoc """
  Strong Customer Authentication (SCA) / Change Request completion flow.

  Many Solaris write operations (SEPA transfers, person updates, adding trusted IBANs,
  etc.) require customer authentication. When triggered, the API returns
  `202 Accepted` with a `change_request_id` in the body. The customer must
  authorise the action before it is executed.

  ## Authentication Methods

  **SMS OTP** — Sends a one-time password to the customer's verified mobile number:

  ```
  POST /change_requests/{id}/authorize/otp   # send SMS
  POST /change_requests/{id}/confirm/otp     # submit code
  ```

  **Device Signing** — Uses the Solaris mobile SDK on the customer's device:

  ```
  GET  /change_requests/{id}/challenge       # get challenge string
  POST /change_requests/{id}/confirm/device  # submit signed token
  ```

  ## Full Flow

      # 1. Initiate any action (e.g. SEPA transfer)
      {:ok, result} = Solaris.Banking.SEPA.create_person_credit_transfer(...)
      change_request_id = result["change_request_id"]

      # 2a. SMS OTP path
      {:ok, _} = Solaris.ChangeRequests.authorize_with_sms(change_request_id)
      # ... customer receives SMS and submits OTP ...
      {:ok, _} = Solaris.ChangeRequests.confirm_with_otp(change_request_id, "483920")

      # 2b. Device signing path
      {:ok, challenge} = Solaris.ChangeRequests.get_device_challenge(change_request_id)
      # ... pass challenge["challenge"] to mobile SDK, get signed_token back ...
      {:ok, _} = Solaris.ChangeRequests.confirm_with_device(change_request_id, signed_token)

  ## Statuses

  | Status | Description |
  |--------|-------------|
  | `AUTHORIZATION_REQUIRED` | Awaiting customer auth |
  | `COMPLETED` | Authorised and executed |
  | `FAILED` | Authentication failed |
  | `EXPIRED` | Challenge window expired |
  """

  alias Solaris.{Client, Error, Pagination}

  # ── Retrieval ─────────────────────────────────────────────────────────────

  @doc """
  Retrieves a change request by ID.

  ## Examples

      {:ok, cr} = Solaris.ChangeRequests.get("cchr_123")
      cr["status"]  # => "AUTHORIZATION_REQUIRED"
  """
  @spec get(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get(change_request_id, opts \\ []) do
    Client.get("/v1/change_requests/#{change_request_id}", opts)
  end

  @doc "Lists change requests for a person."
  @spec list_for_person(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list_for_person(person_id, opts \\ []) do
    query = Pagination.to_query(opts)
    Client.get("/v1/persons/#{person_id}/change_requests", Keyword.put(opts, :query, query))
  end

  @doc "Lists change requests for a business."
  @spec list_for_business(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list_for_business(business_id, opts \\ []) do
    query = Pagination.to_query(opts)
    Client.get("/v1/businesses/#{business_id}/change_requests", Keyword.put(opts, :query, query))
  end

  # ── SMS OTP Flow ──────────────────────────────────────────────────────────

  @doc """
  Initiates an SMS OTP challenge for a change request.

  Sends a one-time password to the customer's registered and verified
  mobile number. The number must have been confirmed via
  `Solaris.Onboarding.Persons.confirm_mobile_number/3` before use.
  """
  @spec authorize_with_sms(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def authorize_with_sms(change_request_id, opts \\ []) do
    Client.post("/v1/change_requests/#{change_request_id}/authorize/otp", %{}, opts)
  end

  @doc """
  Confirms a change request using the SMS OTP code.

  Returns `{:error, %Error{code: :forbidden}}` if the OTP is invalid or expired.

  ## Examples

      {:ok, _} = Solaris.ChangeRequests.confirm_with_otp("cchr_123", "483920")
  """
  @spec confirm_with_otp(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def confirm_with_otp(change_request_id, otp, opts \\ []) do
    Client.post(
      "/v1/change_requests/#{change_request_id}/confirm/otp",
      %{token: otp},
      opts
    )
  end

  # ── Device Signing Flow ───────────────────────────────────────────────────

  @doc """
  Retrieves the device signing challenge string for a change request.

  Pass the returned `challenge["challenge"]` value to the Solaris mobile SDK
  for signing on the customer's enrolled device.
  """
  @spec get_device_challenge(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get_device_challenge(change_request_id, opts \\ []) do
    Client.get("/v1/change_requests/#{change_request_id}/challenge", opts)
  end

  @doc """
  Confirms a change request using a device-signed token.

  The `signed_token` is produced by the Solaris mobile SDK after the customer
  authenticates on their enrolled device.
  """
  @spec confirm_with_device(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def confirm_with_device(change_request_id, signed_token, opts \\ []) do
    Client.post(
      "/v1/change_requests/#{change_request_id}/confirm/device",
      %{token: signed_token},
      opts
    )
  end

  # ── Convenience Helpers ───────────────────────────────────────────────────

  @doc """
  Polls a change request until it reaches a terminal status.

  Useful for synchronous test flows. Not recommended in production — prefer
  listening to the relevant webhook instead.

  ## Options

  | Option | Default | Description |
  |--------|---------|-------------|
  | `:interval_ms` | `2_000` | Polling interval in milliseconds |
  | `:max_attempts` | `15` | Maximum number of poll attempts |
  | `:terminal_statuses` | `["COMPLETED", "FAILED", "EXPIRED"]` | Stop conditions |

  ## Examples

      {:ok, completed} = Solaris.ChangeRequests.poll_until_complete("cchr_123")
      completed["status"]  # => "COMPLETED"

      # Returns {:error, :timeout} if never completed within max_attempts
  """
  @spec poll_until_complete(String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t() | :timeout}
  def poll_until_complete(change_request_id, opts \\ []) do
    interval = Keyword.get(opts, :interval_ms, 2_000)
    max_attempts = Keyword.get(opts, :max_attempts, 15)
    terminal = Keyword.get(opts, :terminal_statuses, ["COMPLETED", "FAILED", "EXPIRED"])

    do_poll(change_request_id, interval, max_attempts, terminal, 0)
  end

  # ── Private ───────────────────────────────────────────────────────────────

  @spec do_poll(String.t(), pos_integer(), non_neg_integer(), [String.t()], non_neg_integer()) ::
          {:ok, map()} | {:error, Error.t() | :timeout}
  defp do_poll(_id, _interval, max, _terminal, attempts) when attempts >= max do
    {:error, :timeout}
  end

  defp do_poll(id, interval, max, terminal, attempts) do
    case get(id) do
      {:ok, %{"status" => status} = cr} ->
        if status in terminal do
          {:ok, cr}
        else
          Process.sleep(interval)
          do_poll(id, interval, max, terminal, attempts + 1)
        end

      {:error, _reason} = err ->
        err
    end
  end
end
