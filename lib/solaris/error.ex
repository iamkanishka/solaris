defmodule Solaris.Error do
  @moduledoc """
  Structured error type returned by all Solaris API calls.

  All public API functions return either `{:ok, result}` or
  `{:error, %Solaris.Error{}}`, never raw exceptions.

  ## Fields

  | Field | Type | Description |
  |-------|------|-------------|
  | `:code` | `t:code/0` | Normalized atom error code |
  | `:message` | `String.t()` | Human-readable description |
  | `:status` | `integer() \| nil` | HTTP status code |
  | `:details` | `[map()] \| nil` | Raw error objects from Solaris API |
  | `:request_id` | `String.t() \| nil` | `X-Request-Id` from the failed request |
  | `:change_request_id` | `String.t() \| nil` | Present when SCA/2FA is required |

  ## Error Codes

  | Code | HTTP | Description |
  |------|------|-------------|
  | `:unauthorized` | 401 | Invalid or missing credentials |
  | `:forbidden` | 403 | Insufficient permissions |
  | `:not_found` | 404 | Resource does not exist |
  | `:conflict` | 409 | State conflict (e.g. duplicate) |
  | `:unprocessable_entity` | 422 | Validation failure |
  | `:rate_limited` | 429 | Too many requests |
  | `:internal_server_error` | 500 | Solaris server error |
  | `:bad_gateway` | 502 | Upstream error |
  | `:service_unavailable` | 503 | Service temporarily down |
  | `:timeout` | — | HTTP timeout |
  | `:network_error` | — | TCP/DNS-level failure |
  | `:invalid_params` | — | Invalid arguments to SDK function |
  | `:validation_error` | — | Local validation failure |
  | `:unknown` | — | Unmapped HTTP status |
  """

  @type code ::
          :unauthorized
          | :forbidden
          | :not_found
          | :conflict
          | :unprocessable_entity
          | :rate_limited
          | :internal_server_error
          | :service_unavailable
          | :bad_gateway
          | :timeout
          | :network_error
          | :invalid_params
          | :validation_error
          | :unknown

  @type t :: %__MODULE__{
          code: code(),
          message: String.t(),
          status: integer() | nil,
          details: [map()] | nil,
          request_id: String.t() | nil,
          change_request_id: String.t() | nil
        }

  defexception [
    :code,
    :message,
    :status,
    :details,
    :request_id,
    :change_request_id
  ]

  @impl Exception
  @spec message(t()) :: String.t()
  def message(%__MODULE__{code: code, message: msg, status: status}) do
    prefix = if status, do: "[#{status}]", else: "[#{code}]"
    "#{prefix} #{msg}"
  end

  @doc """
  Builds a `Solaris.Error` from a `Req.Response` map.

  Extracts the error code, message, details, request ID, and
  change_request_id from the response status and body.
  """
  @spec from_response(%{
          required(:status) => integer(),
          required(:body) => term(),
          required(:headers) => term(),
          optional(atom()) => term()
        }) :: t()
  def from_response(%{status: status, body: body, headers: headers}) do
    %__MODULE__{
      code: code_for_status(status),
      message: extract_message(body, status),
      status: status,
      details: extract_details(body),
      request_id: extract_header(headers, "x-request-id"),
      change_request_id: extract_change_request_id(body)
    }
  end

  @doc "Builds a `Solaris.Error` from a caught Req/Mint exception."
  @spec from_exception(Exception.t() | map()) :: t()
  def from_exception(%{reason: :timeout}) do
    %__MODULE__{code: :timeout, message: "Request timed out"}
  end

  def from_exception(%{reason: reason}) when is_atom(reason) do
    %__MODULE__{code: :network_error, message: "Network error: #{reason}"}
  end

  def from_exception(exception) do
    %__MODULE__{code: :network_error, message: Exception.message(exception)}
  end

  @doc "Builds a `:validation_error` with a custom message and optional detail list."
  @spec validation(String.t(), [map()]) :: t()
  def validation(message, details \\ []) do
    %__MODULE__{code: :validation_error, message: message, details: details}
  end

  @doc "Builds an `:invalid_params` error with a custom message."
  @spec invalid_params(String.t()) :: t()
  def invalid_params(message) do
    %__MODULE__{code: :invalid_params, message: message}
  end

  # ── Private ───────────────────────────────────────────────────────────────

  @spec code_for_status(integer()) :: code()
  defp code_for_status(401), do: :unauthorized
  defp code_for_status(403), do: :forbidden
  defp code_for_status(404), do: :not_found
  defp code_for_status(409), do: :conflict
  defp code_for_status(422), do: :unprocessable_entity
  defp code_for_status(429), do: :rate_limited
  defp code_for_status(500), do: :internal_server_error
  defp code_for_status(502), do: :bad_gateway
  defp code_for_status(503), do: :service_unavailable
  defp code_for_status(_status), do: :unknown

  @spec extract_details(map() | term()) :: [map()] | nil
  defp extract_details(%{"errors" => errors}) when is_list(errors), do: errors
  defp extract_details(%{"error" => error}) when is_map(error), do: [error]
  defp extract_details(_body), do: nil

  @spec extract_message(map() | term(), integer()) :: String.t()
  defp extract_message(%{"errors" => [%{"title" => t} | _rest]}, _status), do: t
  defp extract_message(%{"errors" => [%{"detail" => d} | _rest]}, _status), do: d
  defp extract_message(%{"error" => %{"message" => m}}, _status), do: m
  defp extract_message(%{"message" => m}, _status), do: m
  defp extract_message(_body, status), do: "HTTP #{status}"

  @spec extract_change_request_id(map() | term()) :: String.t() | nil
  defp extract_change_request_id(%{"change_request_id" => id}), do: id
  defp extract_change_request_id(_body), do: nil

  @spec extract_header(map() | list(), String.t()) :: String.t() | nil
  defp extract_header(headers, name) when is_map(headers) do
    case Map.get(headers, name) do
      [value | _rest] -> value
      value when is_binary(value) -> value
      _other -> nil
    end
  end

  defp extract_header(headers, name) when is_list(headers) do
    case List.keyfind(headers, name, 0) do
      {_key, value} -> value
      nil -> nil
    end
  end

  defp extract_header(_headers, _name), do: nil
end
