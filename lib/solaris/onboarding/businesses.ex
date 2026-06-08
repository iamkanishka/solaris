defmodule Solaris.Onboarding.Businesses do
  @moduledoc """
  Manage businesses (legal entities) in the Solaris platform.

  Covers: business CRUD, commercial registration lookup, tax identifications,
  documents, legal representatives, beneficial owners, authorized persons,
  signees, and annual turnover.

  ## Notes

  - Updating a non-null field triggers the change-request (SCA) flow.
  - Legal representatives can update any connected person's resource.
  - Tax IDs are mandatory for legal representatives and authorized persons.
  - The first tax identification must be `primary: true`.
  - One tax ID per country per entity.
  - `WIdNr` (Wirtschafts-Identifikationsnummer) is a Germany-specific identifier.
  """

  alias Solaris.{Client, Error, Pagination}

  @base "/v1/businesses"

  # ── Business CRUD ──────────────────────────────────────────────────────────

  @doc """
  Creates a new business.

  ## Required fields (vary by country)

  - `:name` — Legal name
  - `:legal_form` — e.g. `"GmbH"`, `"AG"`, `"SOLE_PROPRIETOR"`
  - `:registration_number`
  - `:registration_issuer` — Issuing authority
  - `:address`
  - `:tax_country`

  ## Examples

      {:ok, business} = Solaris.Onboarding.Businesses.create(%{
        name: "Acme GmbH",
        legal_form: "GMBH",
        registration_number: "HRB 12345",
        registration_issuer: "Amtsgericht Berlin",
        address: %{
          line_1: "Unter den Linden 1",
          postal_code: "10117",
          city: "Berlin",
          country: "DE"
        },
        tax_country: "DE"
      })
  """
  @spec create(map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def create(attrs, opts \\ []) do
    Client.post(@base, attrs, opts)
  end

  @doc "Lists all businesses for the authenticated partner."
  @spec list(keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list(opts \\ []) do
    query = Pagination.to_query(opts)
    Client.get(@base, Keyword.put(opts, :query, query))
  end

  @doc "Streams all businesses across all pages."
  @spec stream(keyword()) :: Enumerable.t()
  def stream(opts \\ []) do
    Pagination.stream(fn cursor ->
      fetch_businesses_page(Keyword.merge(opts, after: cursor))
    end)
  end

  @spec fetch_businesses_page(keyword()) :: {:ok, Pagination.t()} | {:error, Error.t()}
  defp fetch_businesses_page(opts) do
    case list(opts) do
      {:ok, page} -> {:ok, Pagination.from_response(page)}
      {:error, _reason} = err -> err
    end
  end

  @doc "Retrieves a specific business by ID."
  @spec get(String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get(business_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}", opts)
  end

  @doc "Updates a business. May return 202 with change_request_id for SCA."
  @spec update(String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def update(business_id, attrs, opts \\ []) do
    Client.patch("#{@base}/#{business_id}", attrs, opts)
  end

  @doc """
  Records the annual turnover for a business.

  ## Examples

      {:ok, _} = Solaris.Onboarding.Businesses.create_annual_turnover("cbac_123", %{
        amount: 500_000_00,
        currency: "EUR",
        year: 2023
      })
  """
  @spec create_annual_turnover(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_annual_turnover(business_id, attrs, opts \\ []) do
    Client.post("#{@base}/#{business_id}/annual_turnover", attrs, opts)
  end

  # ── Commercial Registration Lookup ─────────────────────────────────────────

  @doc """
  Searches for a commercial registration by company name and country.

  ## Examples

      {:ok, results} = Solaris.Onboarding.Businesses.search_registration(
        name: "Acme",
        country: "DE"
      )
  """
  @spec search_registration(keyword(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def search_registration(search_params, opts \\ []) do
    query = Keyword.take(search_params, [:name, :country, :city])
    Client.get("/v1/commercial_registrations/search_by_name", Keyword.put(opts, :query, query))
  end

  @doc """
  Finds a commercial registration by registration number and issuer.

  ## Examples

      {:ok, reg} = Solaris.Onboarding.Businesses.find_registration(
        registration_number: "HRB 12345",
        registration_issuer: "Amtsgericht Berlin",
        country: "DE"
      )
  """
  @spec find_registration(keyword(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def find_registration(params, opts \\ []) do
    query = Keyword.take(params, [:registration_number, :registration_issuer, :country])
    Client.get("/v1/commercial_registrations/find", Keyword.put(opts, :query, query))
  end

  # ── Tax Identifications ────────────────────────────────────────────────────

  @doc """
  Creates a tax identification for a business.

  ## Examples

      {:ok, tax_id} = Solaris.Onboarding.Businesses.create_tax_identification("cbac_123", %{
        country: "DE",
        number: "29/815/08152",
        primary: true
      })
  """
  @spec create_tax_identification(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_tax_identification(business_id, attrs, opts \\ []) do
    Client.post("#{@base}/#{business_id}/tax_identifications", attrs, opts)
  end

  @doc "Lists all tax identifications for a business."
  @spec list_tax_identifications(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_tax_identifications(business_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/tax_identifications", opts)
  end

  @doc "Retrieves a specific tax identification."
  @spec get_tax_identification(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_tax_identification(business_id, tax_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/tax_identifications/#{tax_id}", opts)
  end

  @doc "Updates a tax identification."
  @spec update_tax_identification(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def update_tax_identification(business_id, tax_id, attrs, opts \\ []) do
    Client.patch("#{@base}/#{business_id}/tax_identifications/#{tax_id}", attrs, opts)
  end

  # ── Business Identification Numbers (WIdNr) ────────────────────────────────

  @doc """
  Creates a Wirtschafts-Identifikationsnummer (Germany-specific business ID).

  ## Examples

      {:ok, widnr} = Solaris.Onboarding.Businesses.create_identification_number("cbac_123", %{
        number: "DE123456789",
        country: "DE"
      })
  """
  @spec create_identification_number(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_identification_number(business_id, attrs, opts \\ []) do
    Client.post("#{@base}/#{business_id}/identification_numbers", attrs, opts)
  end

  @doc "Retrieves the identification number for a business."
  @spec get_identification_number(String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_identification_number(business_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/identification_numbers", opts)
  end

  @doc "Updates the identification number."
  @spec update_identification_number(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def update_identification_number(business_id, attrs, opts \\ []) do
    Client.patch("#{@base}/#{business_id}/identification_numbers", attrs, opts)
  end

  # ── Documents ──────────────────────────────────────────────────────────────

  @doc """
  Uploads a document for a business.

  ## Options

  - `:document_type` — e.g. `"ARTICLES_OF_ASSOCIATION"`, `"FINANCIAL_STATEMENT"`, `"OTHER"`
  - `:customer_accessible` — boolean
  - `:filename`, `:content_type`
  """
  @spec upload_document(String.t(), binary(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def upload_document(business_id, file_data, opts \\ []) do
    fields = [
      document_type: Keyword.get(opts, :document_type, "OTHER"),
      customer_accessible: Keyword.get(opts, :customer_accessible, false)
    ]

    Client.upload(
      "#{@base}/#{business_id}/documents",
      file_data,
      Keyword.merge(opts, fields: fields)
    )
  end

  @doc "Lists all documents for a business."
  @spec list_documents(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_documents(business_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/documents", opts)
  end

  @doc "Downloads a document's raw binary content."
  @spec download_document(String.t(), String.t(), keyword()) ::
          {:ok, binary()} | {:error, Error.t()}
  def download_document(business_id, document_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/documents/#{document_id}", opts)
  end

  @doc "Updates document attributes."
  @spec update_document(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def update_document(business_id, document_id, attrs, opts \\ []) do
    Client.patch("#{@base}/#{business_id}/documents/#{document_id}", attrs, opts)
  end

  # ── Legal Representatives ──────────────────────────────────────────────────

  @doc """
  Creates a legal representative for a business.

  ## Required fields

  - `:person_id` — ID of a previously created person
  - `:representation_type` — `"ALONE"` | `"JOINTLY"` | `"SINGLE_POWER_OF_ATTORNEY"`

  ## Examples

      {:ok, rep} = Solaris.Onboarding.Businesses.create_legal_representative("cbac_123", %{
        person_id: "cper_456",
        representation_type: "ALONE"
      })
  """
  @spec create_legal_representative(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_legal_representative(business_id, attrs, opts \\ []) do
    Client.post("#{@base}/#{business_id}/legal_representatives", attrs, opts)
  end

  @doc "Lists all legal representatives of a business."
  @spec list_legal_representatives(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_legal_representatives(business_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/legal_representatives", opts)
  end

  @doc "Updates a legal representative."
  @spec update_legal_representative(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def update_legal_representative(business_id, rep_id, attrs, opts \\ []) do
    Client.patch("#{@base}/#{business_id}/legal_representatives/#{rep_id}", attrs, opts)
  end

  @doc "Removes a legal representative."
  @spec delete_legal_representative(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def delete_legal_representative(business_id, rep_id, opts \\ []) do
    Client.delete("#{@base}/#{business_id}/legal_representatives/#{rep_id}", opts)
  end

  # ── Beneficial Owners ──────────────────────────────────────────────────────

  @doc """
  Creates a beneficial owner record for a business.

  The linked person must have: salutation, first_name, last_name, birth_date.

  ## Examples

      {:ok, owner} = Solaris.Onboarding.Businesses.create_beneficial_owner("cbac_123", %{
        person_id: "cper_789",
        ownership_percentage: 25,
        is_silent_partner: false
      })
  """
  @spec create_beneficial_owner(String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def create_beneficial_owner(business_id, attrs, opts \\ []) do
    Client.post("#{@base}/#{business_id}/beneficial_owners", attrs, opts)
  end

  @doc "Lists all beneficial owners of a business."
  @spec list_beneficial_owners(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_beneficial_owners(business_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/beneficial_owners", opts)
  end

  @doc "Retrieves a specific beneficial owner."
  @spec get_beneficial_owner(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_beneficial_owner(business_id, owner_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/beneficial_owners/#{owner_id}", opts)
  end

  @doc "Updates a beneficial owner."
  @spec update_beneficial_owner(String.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def update_beneficial_owner(business_id, owner_id, attrs, opts \\ []) do
    Client.patch("#{@base}/#{business_id}/beneficial_owners/#{owner_id}", attrs, opts)
  end

  # ── Authorized Persons ─────────────────────────────────────────────────────

  @doc """
  Adds an authorized person to a business account.

  Requires a change request unless the authorized person is a legal representative.
  The change request must be completed by a legal rep with `ALONE` or `nil`
  representation type.
  """
  @spec add_authorized_person(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def add_authorized_person(business_id, person_id, opts \\ []) do
    Client.post("#{@base}/#{business_id}/authorized_persons", %{person_id: person_id}, opts)
  end

  @doc "Lists authorized persons on a business account."
  @spec list_authorized_persons(String.t(), keyword()) ::
          {:ok, list(map())} | {:error, Error.t()}
  def list_authorized_persons(business_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/authorized_persons", opts)
  end

  @doc "Retrieves a specific authorized person."
  @spec get_authorized_person(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_authorized_person(business_id, person_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/authorized_persons/#{person_id}", opts)
  end

  @doc "Removes an authorized person from a business."
  @spec remove_authorized_person(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def remove_authorized_person(business_id, person_id, opts \\ []) do
    Client.delete("#{@base}/#{business_id}/authorized_persons/#{person_id}", opts)
  end

  # ── Signees ────────────────────────────────────────────────────────────────

  @doc "Adds a person as a signee for a business."
  @spec add_signee(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def add_signee(business_id, person_id, opts \\ []) do
    Client.post("#{@base}/#{business_id}/signees", %{person_id: person_id}, opts)
  end

  @doc "Lists all signees for a business."
  @spec list_signees(String.t(), keyword()) :: {:ok, list(map())} | {:error, Error.t()}
  def list_signees(business_id, opts \\ []) do
    Client.get("#{@base}/#{business_id}/signees", opts)
  end

  @doc "Removes a signee from a business."
  @spec remove_signee(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def remove_signee(business_id, person_id, opts \\ []) do
    Client.delete("#{@base}/#{business_id}/signees/#{person_id}", opts)
  end
end
