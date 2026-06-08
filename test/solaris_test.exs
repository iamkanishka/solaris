defmodule Solaris.ConfigTest do
  use ExUnit.Case, async: true

  alias Solaris.Config

  setup do
    Application.put_env(:solaris, :environment, :sandbox)
    Application.put_env(:solaris, :client_id, "test_id")
    Application.put_env(:solaris, :client_secret, "test_secret")
    Application.delete_env(:solaris, :base_url_override)

    on_exit(fn ->
      Application.put_env(:solaris, :environment, :sandbox)
      Application.put_env(:solaris, :client_id, "test_id")
      Application.put_env(:solaris, :client_secret, "test_secret")
      Application.delete_env(:solaris, :base_url_override)
    end)

    :ok
  end

  describe "get/0" do
    test "returns a Config struct with correct defaults" do
      cfg = Config.get()
      assert %Config{} = cfg
      assert cfg.client_id == "test_id"
      assert cfg.client_secret == "test_secret"
      assert cfg.environment == :sandbox
      assert cfg.timeout == 30_000
      assert cfg.max_retries == 3
      assert cfg.pool_size == 10
      assert cfg.telemetry_prefix == [:solaris]
    end
  end

  describe "base_url/0" do
    test "returns sandbox URL for :sandbox environment" do
      Application.put_env(:solaris, :environment, :sandbox)
      assert Config.base_url() == "https://api.solaris-sandbox.de"
    end

    test "returns production URL for :production environment" do
      Application.put_env(:solaris, :environment, :production)
      assert Config.base_url() == "https://api.solarisbank.de"
    end

    test "returns override URL when base_url_override is set" do
      Application.put_env(:solaris, :base_url_override, "http://localhost:4040")
      assert Config.base_url() == "http://localhost:4040"
    end
  end

  describe "validate!/0" do
    test "passes with valid config" do
      assert :ok == Config.validate!()
    end

    test "raises on missing client_id" do
      Application.delete_env(:solaris, :client_id)

      assert_raise ArgumentError, ~r/client_id/, fn ->
        Config.validate!()
      end
    end

    test "raises on missing client_secret" do
      Application.delete_env(:solaris, :client_secret)

      assert_raise ArgumentError, ~r/client_secret/, fn ->
        Config.validate!()
      end
    end

    test "raises on invalid environment" do
      Application.put_env(:solaris, :environment, :staging)

      assert_raise ArgumentError, ~r/environment/, fn ->
        Config.validate!()
      end
    end
  end

  describe "environment/0" do
    test "returns :sandbox" do
      assert Config.environment() == :sandbox
    end

    test "returns :production" do
      Application.put_env(:solaris, :environment, :production)
      assert Config.environment() == :production
    end
  end
end

defmodule Solaris.ErrorTest do
  use ExUnit.Case, async: true

  alias Solaris.Error

  describe "from_response/1" do
    test "maps 401 to :unauthorized" do
      response = %{status: 401, body: %{"message" => "Unauthorized"}, headers: %{}}
      error = Error.from_response(response)
      assert error.code == :unauthorized
      assert error.status == 401
    end

    test "maps 403 to :forbidden" do
      response = %{status: 403, body: %{}, headers: %{}}
      assert Error.from_response(response).code == :forbidden
    end

    test "maps 404 to :not_found with error title" do
      response = %{
        status: 404,
        body: %{"errors" => [%{"title" => "Not Found", "code" => "model_not_found"}]},
        headers: %{}
      }

      error = Error.from_response(response)
      assert error.code == :not_found
      assert error.message == "Not Found"
      assert is_list(error.details)
    end

    test "maps 409 to :conflict" do
      response = %{status: 409, body: %{}, headers: %{}}
      assert Error.from_response(response).code == :conflict
    end

    test "maps 422 to :unprocessable_entity with details" do
      response = %{
        status: 422,
        body: %{
          "errors" => [
            %{"title" => "email is invalid", "detail" => "must be a valid email address"}
          ]
        },
        headers: %{}
      }

      error = Error.from_response(response)
      assert error.code == :unprocessable_entity
      assert is_list(error.details)
      assert length(error.details) == 1
    end

    test "maps 429 to :rate_limited" do
      response = %{status: 429, body: %{}, headers: %{}}
      assert Error.from_response(response).code == :rate_limited
    end

    test "maps 500 to :internal_server_error" do
      response = %{status: 500, body: %{}, headers: %{}}
      assert Error.from_response(response).code == :internal_server_error
    end

    test "maps 502 to :bad_gateway" do
      response = %{status: 502, body: %{}, headers: %{}}
      assert Error.from_response(response).code == :bad_gateway
    end

    test "maps unknown status to :unknown" do
      response = %{status: 418, body: %{}, headers: %{}}
      assert Error.from_response(response).code == :unknown
    end

    test "extracts request_id from map headers" do
      response = %{
        status: 404,
        body: %{},
        headers: %{"x-request-id" => ["req_abc123"]}
      }

      assert Error.from_response(response).request_id == "req_abc123"
    end

    test "extracts request_id from list headers" do
      response = %{
        status: 404,
        body: %{},
        headers: [{"x-request-id", "req_xyz"}]
      }

      assert Error.from_response(response).request_id == "req_xyz"
    end

    test "extracts change_request_id from body" do
      response = %{
        status: 409,
        body: %{"change_request_id" => "cchr_abc123"},
        headers: %{}
      }

      assert Error.from_response(response).change_request_id == "cchr_abc123"
    end

    test "handles missing request_id gracefully" do
      response = %{status: 404, body: %{}, headers: %{}}
      assert is_nil(Error.from_response(response).request_id)
    end
  end

  describe "from_exception/1" do
    test "maps :timeout reason to :timeout code" do
      error = Error.from_exception(%{reason: :timeout})
      assert error.code == :timeout
      assert error.message == "Request timed out"
    end

    test "maps atom reason to :network_error" do
      error = Error.from_exception(%{reason: :econnrefused})
      assert error.code == :network_error
      assert error.message =~ "econnrefused"
    end

    test "maps generic exception to :network_error" do
      error = Error.from_exception(RuntimeError.exception("boom"))
      assert error.code == :network_error
      assert error.message == "boom"
    end
  end

  describe "message/1" do
    test "formats with HTTP status when present" do
      error = %Error{code: :not_found, message: "Resource not found", status: 404}
      assert Error.message(error) == "[404] Resource not found"
    end

    test "uses code when no status" do
      error = %Error{code: :timeout, message: "Timed out"}
      assert Error.message(error) == "[timeout] Timed out"
    end
  end

  describe "validation/2" do
    test "creates validation error with message" do
      error = Error.validation("email is invalid")
      assert error.code == :validation_error
      assert error.message == "email is invalid"
      assert error.details == []
    end

    test "creates validation error with details" do
      details = [%{"field" => "email", "message" => "invalid"}]
      error = Error.validation("Validation failed", details)
      assert error.details == details
    end
  end

  describe "invalid_params/1" do
    test "creates invalid params error" do
      error = Error.invalid_params("person_id is required")
      assert error.code == :invalid_params
      assert error.message == "person_id is required"
    end
  end
end

defmodule Solaris.PaginationTest do
  use ExUnit.Case, async: true

  alias Solaris.Pagination

  describe "from_response/1" do
    test "parses response with data and meta" do
      response = %{
        "data" => [%{"id" => "1"}, %{"id" => "2"}],
        "meta" => %{
          "total" => 100,
          "next_page" => "cursor_xyz",
          "previous_page" => nil
        }
      }

      page = Pagination.from_response(response)

      assert %Pagination{} = page
      assert length(page.data) == 2
      assert page.next_cursor == "cursor_xyz"
      assert is_nil(page.prev_cursor)
      assert page.total == 100
    end

    test "wraps plain list response" do
      data = [%{"id" => "1"}, %{"id" => "2"}]
      page = Pagination.from_response(data)
      assert %Pagination{} = page
      assert page.data == data
      assert is_nil(page.next_cursor)
    end

    test "passes through non-paginated response" do
      response = %{"id" => "cper_123"}
      result = Pagination.from_response(response)
      assert result == response
    end

    test "handles nil next_page in meta" do
      response = %{
        "data" => [%{"id" => "1"}],
        "meta" => %{"total" => 1, "next_page" => nil, "previous_page" => nil}
      }

      page = Pagination.from_response(response)
      assert is_nil(page.next_cursor)
    end
  end

  describe "to_query/1" do
    test "converts page and per_page" do
      result = Pagination.to_query(page: 2, per_page: 50)
      assert Keyword.get(result, :page) == 2
      assert Keyword.get(result, :per_page) == 50
    end

    test "converts cursor params" do
      result = Pagination.to_query(after: "cursor_abc", per_page: 100)
      assert Keyword.get(result, :after) == "cursor_abc"
      assert Keyword.get(result, :per_page) == 100
    end

    test "filters out nil values" do
      result = Pagination.to_query(page: 1, after: nil, before: nil, per_page: 25)
      refute Keyword.has_key?(result, :after)
      refute Keyword.has_key?(result, :before)
      assert Keyword.get(result, :page) == 1
    end

    test "returns empty list when no valid opts" do
      assert [] == Pagination.to_query([])
    end

    test "ignores unknown keys" do
      result = Pagination.to_query(page: 1, sort: :desc)
      refute Keyword.has_key?(result, :sort)
    end
  end

  describe "stream/1" do
    test "streams a single page with no next cursor" do
      fetch_fn = fn _cursor ->
        {:ok, %Pagination{data: [%{"id" => "1"}, %{"id" => "2"}], next_cursor: nil}}
      end

      result = fetch_fn |> Pagination.stream() |> Enum.to_list()
      assert length(result) == 2
      assert Enum.map(result, & &1["id"]) == ["1", "2"]
    end

    test "auto-paginates across multiple pages" do
      {:ok, agent} = Agent.start_link(fn -> 0 end)

      fetch_fn = fn cursor ->
        call_n = Agent.get_and_update(agent, &{&1, &1 + 1})

        case {cursor, call_n} do
          {nil, 0} ->
            {:ok, %Pagination{data: [%{"id" => "a"}], next_cursor: "page2"}}

          {"page2", 1} ->
            {:ok, %Pagination{data: [%{"id" => "b"}], next_cursor: "page3"}}

          {"page3", 2} ->
            {:ok, %Pagination{data: [%{"id" => "c"}], next_cursor: nil}}
        end
      end

      result = fetch_fn |> Pagination.stream() |> Enum.to_list()
      assert Enum.map(result, & &1["id"]) == ["a", "b", "c"]
      Agent.stop(agent)
    end

    test "raises on fetch error" do
      fetch_fn = fn _cursor -> {:error, :something_went_wrong} end

      assert_raise RuntimeError, ~r/fetch error/, fn ->
        fetch_fn
        |> Pagination.stream()
        |> Enum.to_list()
      end
    end

    test "handles raw map response (auto-parses)" do
      fetch_fn = fn _cursor ->
        {:ok,
         %{
           "data" => [%{"id" => "x"}],
           "meta" => %{"next_page" => nil, "previous_page" => nil}
         }}
      end

      result = fetch_fn |> Pagination.stream() |> Enum.to_list()
      assert length(result) == 1
    end
  end

  describe "all/1" do
    test "collects all pages into a list" do
      fetch_fn = fn cursor ->
        case cursor do
          nil -> {:ok, %Pagination{data: [%{"id" => "1"}], next_cursor: "p2"}}
          "p2" -> {:ok, %Pagination{data: [%{"id" => "2"}], next_cursor: nil}}
        end
      end

      assert {:ok, items} = Pagination.all(fetch_fn)
      assert Enum.map(items, & &1["id"]) == ["1", "2"]
    end

    test "returns error tuple on failure" do
      fetch_fn = fn _cursor -> {:error, "network failure"} end
      assert {:error, _reason} = Pagination.all(fetch_fn)
    end
  end
end

defmodule Solaris.WebhooksTest do
  use ExUnit.Case, async: true

  alias Solaris.Webhooks

  @secret "test_webhook_secret_key_32chars!!"
  @payload ~s({"event":"BOOKING","delivery_id":"del_abc123","booking":{"id":"cboo_xyz"}})

  defp compute_sig(body \\ @payload, secret \\ @secret) do
    :crypto.mac(:hmac, :sha256, secret, body)
    |> Base.encode16(case: :lower)
  end

  describe "verify_signature/3" do
    test "returns :ok for valid HMAC-SHA256 signature" do
      assert :ok == Webhooks.verify_signature(@payload, compute_sig(), @secret)
    end

    test "returns error for wrong signature" do
      assert {:error, :invalid_signature} ==
               Webhooks.verify_signature(@payload, "abc123", @secret)
    end

    test "returns error for nil signature" do
      assert {:error, :missing_signature} ==
               Webhooks.verify_signature(@payload, nil, @secret)
    end

    test "returns error for empty string signature" do
      assert {:error, :missing_signature} ==
               Webhooks.verify_signature(@payload, "", @secret)
    end

    test "is case-insensitive for hex signature" do
      uppercase = compute_sig() |> String.upcase()
      assert :ok == Webhooks.verify_signature(@payload, uppercase, @secret)
    end

    test "rejects signature from a different secret" do
      wrong_sig = compute_sig(@payload, "wrong_secret")

      assert {:error, :invalid_signature} ==
               Webhooks.verify_signature(@payload, wrong_sig, @secret)
    end

    test "rejects tampered body" do
      sig = compute_sig()
      tampered = @payload <> " "

      assert {:error, :invalid_signature} ==
               Webhooks.verify_signature(tampered, sig, @secret)
    end
  end

  describe "verify_and_parse/3" do
    test "verifies signature and returns parsed event" do
      sig = compute_sig()
      {:ok, event} = Webhooks.verify_and_parse(@payload, sig, @secret)

      assert event.event_type == "BOOKING"
      assert event.delivery_id == "del_abc123"
      assert is_map(event.payload)
      assert %DateTime{} = event.received_at
    end

    test "returns parse_error for invalid JSON with valid signature" do
      bad_body = "not-json-at-all"
      sig = compute_sig(bad_body)

      assert {:error, :parse_error} ==
               Webhooks.verify_and_parse(bad_body, sig, @secret)
    end

    test "returns invalid_signature for bad signature" do
      assert {:error, :invalid_signature} ==
               Webhooks.verify_and_parse(@payload, "badsig", @secret)
    end

    test "returns missing_signature for nil" do
      assert {:error, :missing_signature} ==
               Webhooks.verify_and_parse(@payload, nil, @secret)
    end
  end

  describe "parse_body/1" do
    test "parses body using event key" do
      body = ~s({"event":"BOOKING","delivery_id":"del_1"})
      {:ok, event} = Webhooks.parse_body(body)
      assert event.event_type == "BOOKING"
      assert event.delivery_id == "del_1"
    end

    test "parses body using event_type key (alternate format)" do
      body = ~s({"event_type":"IDENTIFICATION","delivery_id":"del_2"})
      {:ok, event} = Webhooks.parse_body(body)
      assert event.event_type == "IDENTIFICATION"
    end

    test "defaults to UNKNOWN for missing event key" do
      body = ~s({"delivery_id":"del_3","data":{}})
      {:ok, event} = Webhooks.parse_body(body)
      assert event.event_type == "UNKNOWN"
    end

    test "returns parse_error for invalid JSON" do
      assert {:error, :parse_error} == Webhooks.parse_body("not json {")
    end
  end

  describe "dispatch/2" do
    defmodule TestHandler do
      @behaviour Solaris.Webhooks.Handler

      @impl Solaris.Webhooks.Handler
      def handle_event("BOOKING", _payload, _event), do: :ok
      def handle_event("OK_WITH_VALUE", _payload, _event), do: {:ok, :processed}
      def handle_event("ERROR", _payload, _event), do: {:error, :deliberate_failure}
      def handle_event(_type, _payload, _event), do: :ok
    end

    defp make_event(type) do
      %{
        event_type: type,
        delivery_id: "del_test",
        payload: %{},
        received_at: DateTime.utc_now()
      }
    end

    test "dispatches :ok event and returns :ok" do
      assert :ok == Webhooks.dispatch(make_event("BOOKING"), TestHandler)
    end

    test "dispatches {:ok, value} event" do
      assert {:ok, :processed} == Webhooks.dispatch(make_event("OK_WITH_VALUE"), TestHandler)
    end

    test "passes through {:error, reason} from handler" do
      assert {:error, :deliberate_failure} ==
               Webhooks.dispatch(make_event("ERROR"), TestHandler)
    end

    test "catches handler exceptions and returns error" do
      defmodule RaisingHandler do
        @behaviour Solaris.Webhooks.Handler

        @impl Solaris.Webhooks.Handler
        def handle_event(_type, _payload, _event) do
          raise RuntimeError, "handler exploded"
        end
      end

      assert {:error, _reason} = Webhooks.dispatch(make_event("ANYTHING"), RaisingHandler)
    end
  end

  describe "known_event_types/0" do
    test "returns a non-empty list of strings" do
      types = Webhooks.known_event_types()
      assert is_list(types)
      assert Enum.all?(types, &is_binary/1)
    end

    test "includes all critical event types" do
      types = Webhooks.known_event_types()
      assert "BOOKING" in types
      assert "IDENTIFICATION" in types
      assert "SCA_CHALLENGE" in types
      assert "PERSON_CHANGED" in types
      assert "CONSUMER_LOAN_APPLICATION" in types
      assert "TRADE_FINANCE_TRADE" in types
    end
  end
end

defmodule Solaris.Webhooks.HandlerTest do
  use ExUnit.Case, async: true

  alias Solaris.Webhooks.LoggingHandler

  describe "LoggingHandler" do
    test "handle_event/3 returns :ok for any event" do
      event = %{
        event_type: "BOOKING",
        delivery_id: "del_1",
        payload: %{"booking" => %{"id" => "cboo_1"}},
        received_at: DateTime.utc_now()
      }

      assert :ok == LoggingHandler.handle_event("BOOKING", event.payload, event)
    end

    test "implements the Handler behaviour" do
      assert :ok ==
               LoggingHandler.handle_event("UNKNOWN_EVENT", %{}, %{
                 event_type: "UNKNOWN_EVENT",
                 delivery_id: "del_x",
                 payload: %{},
                 received_at: DateTime.utc_now()
               })
    end
  end
end
