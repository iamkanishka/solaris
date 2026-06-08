defmodule Solaris.Onboarding.Persons do
  @moduledoc """
  Manage persons in the Solaris platform.

  Covers: person CRUD, mobile numbers, tax identifications, documents,
  language settings, and authorized persons.

  ## Notes

  - Do **not** use real personal data on the Sandbox environment.
  - Do **not** default `tax_country` to the person's residence country —
    always collect it separately.
  - Updating a non-null field triggers the change-request (SCA) flow.
    A `202` response includes a `change_request_id`.
  """

  alias Solaris.{Client, Error, Pagination}

  @base "/v1/persons"

  # ── Person CRUD ────────────────────────────────────────────────────────────

  @doc """
  Creates a new person.

  ## Required fields (vary by country/product — see Solaris docs)

  - `:first_name`
  - `:last_name`
  - `:email`
  - `:birth_date` — ISO 8601 date string or `Date` struct
  - `:nationality` — ISO 3166-1 alpha-2 country code

  ## Optional fields

  - `:salutation` — `"MR"` | `"MS"` | `"DIVERSE"` | `"UNKNOWN"`
  - `:address` — `%{line_1, postal_code, city, country}`
  - `:mobile_number` — E.164 format
  - `:fatca_relevant` — boolean
  - `:expected_monthly_revenue_cents`
  - `:business_purpose`
  - `:industry`

  ## Examples

      {:ok, person} = Solaris.Onboarding.Persons.create(%{
        first_name: "Jane",
        last_name: "Doe",
        email: "jane@example.com",
        birth_date: "1990-01-15",
        nationality: "DE"
      })
  """
  @spec create(map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def create(attrs, opts \\ []) do
    Client.post(@base, attrs, opts)
  end

  @doc """
  Lists all persons for the authenticated partner.

  ## Options

  - `:page` — page number
  - `:per_page` — results per page (default: 10, max: 100)
  - `:after` — cursor for next page
  - `:before` — cursor for previous page

  ## Examples

      {:ok, persons} = Solaris.Onboarding.Persons.list()
      {:ok, page} = Solaris.Onboarding.Persons.list(per_page: 50)
  """
  @spec list(keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list(opts \\ []) do
    query = Pagination.to_query(opts)
    Client.get(@base, Keyword.put(opts, :query, query))
  end

  @doc """
  Streams all persons across all pages.

  ## Examples

      Solaris.Onboarding.Persons.stream()
      |> Stream.each(fn person -> IO.inspect(person["id"]) end)
      |> Stream.run()
  """
  @spec stream(keyword()) :: Enumerable.t()
  def stream(opts \\ []) do
    Pagination.stream(fn cursor ->
      fetch_persons_page(Keyword.merge(opts, after: cursor))
    end)
  end

  @spec fetch_persons_page(keyword()) :: {:ok, Pagination.t()} | {:error, Error.t()}
  defp fetch_persons_page(opts) do
    case list(opts) do
      {:ok, page} -> {:ok, Pagination.from_response(page)}
      {:error, _reason} = err -> err
    end
  end

  @doc """
  Retrieves a specific person by ID.

  ## Examples

      {:ok, person} = Solaris.Onboarding.Persons.get("cper_123")
  """
  @spec get(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get(person_id, opts \\ []) do
    Client.get("#{@base}/#{person_id}", opts)
  end

  @doc """
  Updates a person's attributes.

  Updating a previously-set field triggers the change-request SCA flow.
  A `202` response includes `change_request_id` — this must be completed
  via `Solaris.Onboarding.ChangeRequests` before changes take effect.

  ## Examples

      {:ok, result} = Solaris.Onboarding.Persons.update("cper_123", %{
        email: "new@example.com"
      })
  """
  @spec update(String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def update(person_id, attrs, opts \\ []) do
    Client.patch("#{@base}/#{person_id}", attrs, opts)
  end

  # ── Mobile Numbers ─────────────────────────────────────────────────────────

  @doc """
  Registers a mobile number for a person.

  Only one mobile number per person. The number must be verified via OTP
  before it's usable for 2FA. API automatically normalizes formatting.

  ## Examples

      {:ok, mobile} = Solaris.Onboarding.Persons.create_mobile_number("cper_123", "+491701234567")
  """
  @spec create_mobile_number(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_mobile_number(person_id, number, opts \\ []) do
    Client.post("#{@base}/#{person_id}/mobile_number", %{number: number}, opts)
  end

  @doc """
  Retrieves the registered mobile number for a person.
  Returns `{:error, %Error{code: :not_found}}` if none registered.
  """
  @spec get_mobile_number(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get_mobile_number(person_id, opts \\ []) do
    Client.get("#{@base}/#{person_id}/mobile_number", opts)
  end

  @doc """
  Deletes the registered mobile number.
  Triggers a change request if the number was already confirmed.
  """
  @spec delete_mobile_number(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def delete_mobile_number(person_id, opts \\ []) do
    Client.delete("#{@base}/#{person_id}/mobile_number", opts)
  end

  @doc """
  Initiates an OTP SMS challenge to verify the mobile number.
  Rate-limited to 60 SMS/hour.
  """
  @spec authorize_mobile_number(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def authorize_mobile_number(person_id, opts \\ []) do
    Client.post("#{@base}/#{person_id}/mobile_number/authorize", %{}, opts)
  end

  @doc """
  Confirms the OTP sent to the mobile number.

  Returns `{:error, %Error{code: :forbidden}}` if OTP is expired or invalid.

  ## Examples

      {:ok, result} = Solaris.Onboarding.Persons.confirm_mobile_number("cper_123", "123456")
  """
  @spec confirm_mobile_number(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def confirm_mobile_number(person_id, otp, opts \\ []) do
    Client.post("#{@base}/#{person_id}/mobile_number/confirm", %{token: otp}, opts)
  end

  @doc """
  Requests a new 2FA challenge for the mobile number.
  """
  @spec reauthorize_mobile_number(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def reauthorize_mobile_number(person_id, opts \\ []) do
    Client.post("#{@base}/#{person_id}/mobile_number/reauthorize", %{}, opts)
  end

  # ── Tax Identifications ────────────────────────────────────────────────────

  @doc """
  Creates a tax identification record for a person.

  - First submission must be `primary: true`
  - Adding a new primary automatically demotes the old primary
  - One tax ID per country per person

  ## Examples

      {:ok, tax_id} = Solaris.Onboarding.Persons.create_tax_identification("cper_123", %{
        country: "DE",
        number: "12345678901",
        primary: true,
        reason_no_number: nil
      })
  """
  @spec create_tax_identification(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_tax_identification(person_id, attrs, opts \\ []) do
    Client.post("#{@base}/#{person_id}/tax_identifications", attrs, opts)
  end

  @doc "Lists all tax identifications for a person."
  @spec list_tax_identifications(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_tax_identifications(person_id, opts \\ []) do
    Client.get("#{@base}/#{person_id}/tax_identifications", opts)
  end

  @doc "Retrieves a specific tax identification."
  @spec get_tax_identification(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_tax_identification(person_id, tax_id, opts \\ []) do
    Client.get("#{@base}/#{person_id}/tax_identifications/#{tax_id}", opts)
  end

  @doc "Updates a tax identification."
  @spec update_tax_identification(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def update_tax_identification(person_id, tax_id, attrs, opts \\ []) do
    Client.patch("#{@base}/#{person_id}/tax_identifications/#{tax_id}", attrs, opts)
  end

  # ── Documents ──────────────────────────────────────────────────────────────

  @doc """
  Uploads a document for a person (multipart/form-data).

  ## Options

  - `:document_type` — e.g. `"BANK_STATEMENT"`, `"TAX_CERTIFICATE"`, `"OTHER"`
  - `:customer_accessible` — boolean (default: false)
  - `:filename` — original file name
  - `:content_type` — MIME type (default: `"application/octet-stream"`)

  ## Examples

      {:ok, doc} = Solaris.Onboarding.Persons.upload_document(
        "cper_123",
        File.read!("statement.pdf"),
        document_type: "BANK_STATEMENT",
        filename: "statement.pdf",
        content_type: "application/pdf"
      )
  """
  @spec upload_document(String.t(), binary(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def upload_document(person_id, file_data, opts \\ []) do
    fields = [
      document_type: Keyword.get(opts, :document_type, "OTHER"),
      customer_accessible: Keyword.get(opts, :customer_accessible, false)
    ]

    Client.upload(
      "#{@base}/#{person_id}/documents",
      file_data,
      Keyword.merge(opts, fields: fields)
    )
  end

  @doc "Lists all documents for a person."
  @spec list_documents(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_documents(person_id, opts \\ []) do
    Client.get("#{@base}/#{person_id}/documents", opts)
  end

  @doc "Downloads a document's raw binary content."
  @spec download_document(String.t(), String.t(), keyword()) ::
          {:ok, binary()} | {:error, Error.t()}
  def download_document(person_id, document_id, opts \\ []) do
    Client.get("#{@base}/#{person_id}/documents/#{document_id}", opts)
  end

  @doc "Retrieves document metadata."
  @spec get_document(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_document(person_id, document_id, opts \\ []) do
    Client.get("#{@base}/#{person_id}/documents/#{document_id}/metadata", opts)
  end

  @doc "Updates document attributes."
  @spec update_document(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def update_document(person_id, document_id, attrs, opts \\ []) do
    Client.patch("#{@base}/#{person_id}/documents/#{document_id}", attrs, opts)
  end

  @doc "Deletes a document."
  @spec delete_document(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def delete_document(person_id, document_id, opts \\ []) do
    Client.delete("#{@base}/#{person_id}/documents/#{document_id}", opts)
  end

  # ── Language Settings ──────────────────────────────────────────────────────

  @doc """
  Sets the preferred language for a person (overwrites previous).

  ## Examples

      {:ok, _} = Solaris.Onboarding.Persons.set_language("cper_123", "de")
  """
  @spec set_language(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def set_language(person_id, language_code, opts \\ []) do
    Client.post("#{@base}/#{person_id}/settings", %{language: language_code}, opts)
  end

  @doc "Retrieves the person's language settings."
  @spec get_language(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get_language(person_id, opts \\ []) do
    Client.get("#{@base}/#{person_id}/settings", opts)
  end

  # ── Authorized Persons ─────────────────────────────────────────────────────

  @doc """
  Adds an authorized person to a person's account.
  Triggers a change request if the person account already has an authorized person.
  """
  @spec add_authorized_person(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def add_authorized_person(person_id, authorized_person_id, opts \\ []) do
    Client.post(
      "#{@base}/#{person_id}/authorized_persons",
      %{person_id: authorized_person_id},
      opts
    )
  end

  @doc "Lists authorized persons on a person's account."
  @spec list_authorized_persons(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_authorized_persons(person_id, opts \\ []) do
    Client.get("#{@base}/#{person_id}/authorized_persons", opts)
  end

  @doc "Removes an authorized person."
  @spec remove_authorized_person(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def remove_authorized_person(person_id, authorized_person_id, opts \\ []) do
    Client.delete("#{@base}/#{person_id}/authorized_persons/#{authorized_person_id}", opts)
  end

  # ── Identification Documents ────────────────────────────────────────────────

  @doc """
  Uploads an identification document (e.g. passport, ID card) for a person.

  Identification documents are distinct from general documents — they are
  used specifically for KYC/AML verification and are stored separately.

  ## Options

  - `:document_type` — e.g. `"PASSPORT"`, `"NATIONAL_ID_CARD"`, `"DRIVERS_LICENSE"`
  - `:side` — `"front"` | `"back"` (for two-sided documents)
  - `:filename`, `:content_type`

  ## Examples

      {:ok, doc} = Solaris.Onboarding.Persons.upload_identification_document(
        "cper_123",
        File.read!("passport.jpg"),
        document_type: "PASSPORT",
        side: "front",
        filename: "passport_front.jpg",
        content_type: "image/jpeg"
      )
  """
  @spec upload_identification_document(String.t(), binary(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def upload_identification_document(person_id, file_data, opts \\ []) do
    fields =
      opts
      |> Keyword.take([:document_type, :side])
      |> Enum.reject(fn {_k, v} -> is_nil(v) end)

    Client.upload(
      "#{@base}/#{person_id}/identification_documents",
      file_data,
      Keyword.merge(opts, fields: fields)
    )
  end

  @doc "Lists identification documents for a person."
  @spec list_identification_documents(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_identification_documents(person_id, opts \\ []) do
    Client.get("#{@base}/#{person_id}/identification_documents", opts)
  end

  # ── Sandbox Helpers ────────────────────────────────────────────────────────

  @doc """
  **Sandbox only.** Simulates an expired ID document for a person.
  Useful for testing re-identification flows.
  """
  @spec simulate_id_document_expiry(String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def simulate_id_document_expiry(person_id, opts \\ []) do
    if Solaris.Config.environment() == :production do
      {:error, Solaris.Error.invalid_params("test_id_document_update is sandbox-only")}
    else
      Client.post("#{@base}/#{person_id}/test_id_document_update", %{}, opts)
    end
  end
end
