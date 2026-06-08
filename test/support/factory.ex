defmodule Solaris.TestSupport.Factory do
  @moduledoc "Test data factories for Solaris resources."

  def person_attrs(overrides \\ %{}) do
    Map.merge(
      %{
        "first_name" => "Jane",
        "last_name" => "Doe",
        "email" => "jane.doe@example.com",
        "birth_date" => "1990-01-15",
        "nationality" => "DE",
        "salutation" => "MS",
        "address" => %{
          "line_1" => "Unter den Linden 1",
          "postal_code" => "10117",
          "city" => "Berlin",
          "country" => "DE"
        }
      },
      overrides
    )
  end

  def person_response(overrides \\ %{}) do
    Map.merge(
      %{
        "id" => "cper_#{unique_id()}",
        "first_name" => "Jane",
        "last_name" => "Doe",
        "email" => "jane.doe@example.com",
        "birth_date" => "1990-01-15",
        "nationality" => "DE",
        "status" => "ACTIVE",
        "created_at" => "2024-01-01T00:00:00Z",
        "updated_at" => "2024-01-01T00:00:00Z"
      },
      overrides
    )
  end

  def business_attrs(overrides \\ %{}) do
    Map.merge(
      %{
        "name" => "Acme GmbH",
        "legal_form" => "GMBH",
        "registration_number" => "HRB 12345",
        "registration_issuer" => "Amtsgericht Berlin",
        "tax_country" => "DE",
        "address" => %{
          "line_1" => "Unter den Linden 1",
          "postal_code" => "10117",
          "city" => "Berlin",
          "country" => "DE"
        }
      },
      overrides
    )
  end

  def business_response(overrides \\ %{}) do
    Map.merge(
      %{
        "id" => "cbac_#{unique_id()}",
        "name" => "Acme GmbH",
        "legal_form" => "GMBH",
        "status" => "ACTIVE",
        "created_at" => "2024-01-01T00:00:00Z"
      },
      overrides
    )
  end

  def account_response(overrides \\ %{}) do
    Map.merge(
      %{
        "id" => "cacc_#{unique_id()}",
        "iban" => "DE89370400440532013000",
        "bic" => "COBADEFFXXX",
        "status" => "ACTIVE",
        "currency" => "EUR",
        "account_type" => "CHECKING_PERSONAL",
        "balance" => %{"amount" => 0, "currency" => "EUR", "unit" => "cents"},
        "available_balance" => %{"amount" => 0, "currency" => "EUR", "unit" => "cents"}
      },
      overrides
    )
  end

  def card_response(overrides \\ %{}) do
    Map.merge(
      %{
        "id" => "ccard_#{unique_id()}",
        "type" => "VIRTUAL_VISA_BUSINESS_DEBIT",
        "status" => "ACTIVE",
        "line_1" => "Jane Doe",
        "masked_pan" => "****4242"
      },
      overrides
    )
  end

  def change_request_response(overrides \\ %{}) do
    Map.merge(
      %{
        "id" => "cchr_#{unique_id()}",
        "status" => "AUTHORIZATION_REQUIRED",
        "change_request_type" => "PERSON_UPDATE"
      },
      overrides
    )
  end

  def paginated_response(data, overrides \\ %{}) do
    Map.merge(
      %{
        "data" => data,
        "meta" => %{
          "total" => length(data),
          "next_page" => nil,
          "previous_page" => nil
        }
      },
      overrides
    )
  end

  defp unique_id do
    :crypto.strong_rand_bytes(6) |> Base.hex_encode32(case: :lower, padding: false)
  end
end
