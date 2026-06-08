defmodule Solaris.TestCase do
  @moduledoc """
  Base test case for Solaris unit tests.

  Sets up Bypass for HTTP mocking and provides helpers for
  stubbing API responses.

  ## Usage

      defmodule Solaris.SomeModuleTest do
        use Solaris.TestCase

        test "creates a person", %{bypass: bypass} do
          expect_post(bypass, "/v1/persons", Factory.person_response())

          assert {:ok, person} = Solaris.Onboarding.Persons.create(Factory.person_attrs())
          assert person["id"] =~ "cper_"
        end
      end
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      import Solaris.TestCase
      # credo:disable-for-next-line Credo.Check.Consistency.MultiAliasImportRequireUse
      alias Solaris.TestSupport.Factory

      setup :setup_bypass
    end
  end

  @spec setup_bypass(map()) :: {:ok, keyword()}
  def setup_bypass(_context) do
    bypass = Bypass.open()

    Application.put_env(:solaris, :environment, :sandbox)
    Application.put_env(:solaris, :client_id, "test_client_id")
    Application.put_env(:solaris, :client_secret, "test_client_secret")

    bypass_url = "http://localhost:#{bypass.port}"
    Application.put_env(:solaris, :base_url_override, bypass_url)

    on_exit(fn ->
      Application.delete_env(:solaris, :base_url_override)
    end)

    {:ok, bypass: bypass, bypass_url: bypass_url}
  end

  # ── HTTP Stub Helpers ───────────────────────────────────────────────────────

  @spec expect_get(Bypass.t(), String.t(), term(), pos_integer()) :: :ok
  def expect_get(bypass, path, response_body, status \\ 200) do
    Bypass.expect_once(bypass, "GET", path, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(status, Jason.encode!(response_body))
    end)
  end

  @spec expect_post(Bypass.t(), String.t(), term(), pos_integer()) :: :ok
  def expect_post(bypass, path, response_body, status \\ 201) do
    Bypass.expect_once(bypass, "POST", path, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(status, Jason.encode!(response_body))
    end)
  end

  @spec expect_patch(Bypass.t(), String.t(), term(), pos_integer()) :: :ok
  def expect_patch(bypass, path, response_body, status \\ 200) do
    Bypass.expect_once(bypass, "PATCH", path, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(status, Jason.encode!(response_body))
    end)
  end

  @spec expect_put(Bypass.t(), String.t(), term(), pos_integer()) :: :ok
  def expect_put(bypass, path, response_body, status \\ 200) do
    Bypass.expect_once(bypass, "PUT", path, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(status, Jason.encode!(response_body))
    end)
  end

  @spec expect_delete(Bypass.t(), String.t(), term(), pos_integer()) :: :ok
  def expect_delete(bypass, path, response_body \\ %{}, status \\ 200) do
    Bypass.expect_once(bypass, "DELETE", path, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(status, Jason.encode!(response_body))
    end)
  end

  @spec expect_error(Bypass.t(), String.t(), String.t(), atom(), String.t()) :: :ok
  def expect_error(bypass, method, path, code, message) do
    Bypass.expect_once(bypass, method, path, fn conn ->
      body =
        Jason.encode!(%{
          "errors" => [%{"title" => message, "code" => to_string(code)}]
        })

      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(http_status_for(code), body)
    end)
  end

  @spec http_status_for(atom()) :: pos_integer()
  defp http_status_for(:not_found), do: 404
  defp http_status_for(:unauthorized), do: 401
  defp http_status_for(:unprocessable_entity), do: 422
  defp http_status_for(:rate_limited), do: 429
  defp http_status_for(_code), do: 500
end
