defmodule Solaris.Client do
  @moduledoc """
  Core HTTP client for all Solaris API requests.

  Features:

  - OAuth2 Bearer token injection (via `Solaris.Auth`)
  - Automatic retry with exponential back-off on 429/5xx
  - Telemetry events on every request
  - Auto-generated idempotency keys on POST/PUT/PATCH (override with `:idempotency_key`)
  - Multipart/form-data support for document uploads
  - Per-request config overrides via keyword opts

  All functions return `{:ok, body}` or `{:error, %Solaris.Error{}}`.
  """

  require Logger

  alias Solaris.{Auth, Config, Error}

  @retryable_statuses [429, 500, 502, 503, 504]
  @idempotent_methods [:post, :put, :patch]

  @typep headers :: [{String.t(), String.t()}]
  @typep body :: map() | list() | binary() | {:multipart, binary(), keyword()} | nil

  # ── Public API ─────────────────────────────────────────────────────────────

  @doc "Performs an authenticated GET request."
  @spec get(String.t(), keyword()) :: {:ok, term()} | {:error, Error.t()}
  def get(path, opts \\ []), do: request(:get, path, nil, opts)

  @doc "Performs an authenticated POST request."
  @spec post(String.t(), body(), keyword()) :: {:ok, term()} | {:error, Error.t()}
  def post(path, body \\ nil, opts \\ []), do: request(:post, path, body, opts)

  @doc "Performs an authenticated PATCH request."
  @spec patch(String.t(), body(), keyword()) :: {:ok, term()} | {:error, Error.t()}
  def patch(path, body \\ nil, opts \\ []), do: request(:patch, path, body, opts)

  @doc "Performs an authenticated PUT request."
  @spec put(String.t(), body(), keyword()) :: {:ok, term()} | {:error, Error.t()}
  def put(path, body \\ nil, opts \\ []), do: request(:put, path, body, opts)

  @doc "Performs an authenticated DELETE request."
  @spec delete(String.t(), keyword()) :: {:ok, term()} | {:error, Error.t()}
  def delete(path, opts \\ []), do: request(:delete, path, nil, opts)

  @doc """
  Uploads a file as `multipart/form-data`.

  Used for document upload endpoints. Pass the raw binary file data and
  use opts to supply `:document_type`, `:filename`, `:content_type`, `:fields`.

  ## Examples

      Client.upload("/v1/persons/cper_123/documents", pdf_bytes,
        document_type: "BANK_STATEMENT",
        filename: "statement.pdf",
        content_type: "application/pdf"
      )
  """
  @spec upload(String.t(), binary(), keyword()) :: {:ok, term()} | {:error, Error.t()}
  def upload(path, file_data, opts \\ []) do
    request(:post, path, {:multipart, file_data, opts}, opts)
  end

  # ── Core Request ───────────────────────────────────────────────────────────

  @spec request(atom(), String.t(), body(), keyword()) :: {:ok, term()} | {:error, Error.t()}
  defp request(method, path, body, opts) do
    cfg = Config.get()
    max_retries = Keyword.get(opts, :max_retries, cfg.max_retries)
    attempt = Keyword.get(opts, :_attempt, 0)
    start_time = System.monotonic_time()
    metadata = %{method: method, path: path, attempt: attempt}

    :telemetry.execute(
      cfg.telemetry_prefix ++ [:request, :start],
      %{system_time: System.system_time()},
      metadata
    )

    result = do_request(method, path, body, opts, cfg)

    duration = System.monotonic_time() - start_time

    :telemetry.execute(
      cfg.telemetry_prefix ++ [:request, :stop],
      %{duration: duration},
      Map.merge(metadata, %{
        status: result_status(result),
        success: match?({:ok, _value}, result)
      })
    )

    case result do
      {:error, %Error{status: s}} when s in @retryable_statuses and attempt < max_retries ->
        backoff = backoff_ms(attempt)

        Logger.debug(
          "[Solaris] Retrying #{method} #{path} after #{backoff}ms " <>
            "(attempt #{attempt + 1}/#{max_retries})"
        )

        Process.sleep(backoff)
        request(method, path, body, Keyword.put(opts, :_attempt, attempt + 1))

      other ->
        other
    end
  end

  # Separated from request/4 to reduce ABC complexity and keep dialyzer happy
  # about the with/rescue chain being reachable.
  @spec do_request(atom(), String.t(), body(), keyword(), Config.t()) ::
          {:ok, term()} | {:error, Error.t()}
  defp do_request(method, path, body, opts, cfg) do
    token_result = Auth.get_token()

    case token_result do
      {:error, _reason} = err ->
        err

      {:ok, token} ->
        url = build_url(path, Keyword.get(opts, :query, []), cfg)
        headers = build_headers(method, token, opts, cfg)
        req_opts = build_req_opts(method, url, headers, body, opts, cfg)
        execute_and_handle(req_opts)
    end
  end

  @spec build_headers(atom(), String.t(), keyword(), Config.t()) :: headers()
  defp build_headers(method, token, opts, cfg) do
    extra = Keyword.get(opts, :headers, [])

    token
    |> base_headers()
    |> maybe_add_idempotency(method, opts)
    |> maybe_add_api_version(cfg, opts)
    |> Enum.concat(extra)
  end

  defp build_req_opts(method, url, headers, body, opts, cfg) do
    base = [
      method: method,
      url: url,
      headers: headers,
      receive_timeout: Keyword.get(opts, :timeout, cfg.timeout)
    ]

    put_body(base, body)
  end

  defp execute_and_handle(req_opts) do
    case Req.request(req_opts) do
      {:ok, %{status: status, body: body}} when status in 200..299 ->
        {:ok, body}

      {:ok, response} ->
        {:error, Error.from_response(response)}

      {:error, exception} ->
        {:error, Error.from_exception(exception)}
    end
  end

  # ── URL building ───────────────────────────────────────────────────────────

  @spec build_url(String.t(), keyword() | map(), Config.t()) :: String.t()
  defp build_url(path, [], cfg), do: cfg.base_url <> path

  defp build_url(path, query, cfg) do
    cfg.base_url <> path <> "?" <> URI.encode_query(query)
  end

  # ── Header helpers ─────────────────────────────────────────────────────────

  @spec base_headers(String.t()) :: headers()
  defp base_headers(token) do
    vsn = to_string(Application.spec(:solaris, :vsn))

    [
      {"authorization", "Bearer #{token}"},
      {"accept", "application/json"},
      {"content-type", "application/json"},
      {"user-agent", "solaris-elixir/#{vsn}"}
    ]
  end

  @spec maybe_add_idempotency(headers(), atom(), keyword()) :: headers()
  defp maybe_add_idempotency(headers, method, opts) when method in @idempotent_methods do
    key = Keyword.get(opts, :idempotency_key, generate_idempotency_key())
    [{"idempotency-key", key} | headers]
  end

  defp maybe_add_idempotency(headers, _method, _opts), do: headers

  @spec maybe_add_api_version(headers(), Config.t(), keyword()) :: headers()
  defp maybe_add_api_version(headers, cfg, opts) do
    case Keyword.get(opts, :api_version, cfg.api_version) do
      nil -> headers
      version -> [{"solaris-version", version} | headers]
    end
  end

  # ── Body encoding ──────────────────────────────────────────────────────────

  @spec put_body(keyword(), body()) :: keyword()
  defp put_body(req_opts, nil), do: req_opts

  defp put_body(req_opts, {:multipart, file_data, extra_opts}) do
    fields = Keyword.get(extra_opts, :fields, [])
    filename = Keyword.get(extra_opts, :filename, "upload")
    content_type = Keyword.get(extra_opts, :content_type, "application/octet-stream")

    field_parts = Enum.map(fields, fn {k, v} -> {to_string(k), to_string(v)} end)
    file_part = {:file, file_data, filename: filename, content_type: content_type}

    req_opts
    |> Keyword.put(:form_multipart, field_parts ++ [file_part])
    |> Keyword.update(:headers, [], fn h ->
      Enum.reject(h, &match?({"content-type", _v}, &1))
    end)
  end

  defp put_body(req_opts, body) when is_map(body) or is_list(body) do
    Keyword.put(req_opts, :json, body)
  end

  defp put_body(req_opts, body) when is_binary(body) do
    Keyword.put(req_opts, :body, body)
  end

  # ── Utilities ─────────────────────────────────────────────────────────────

  @spec backoff_ms(non_neg_integer()) :: pos_integer()
  defp backoff_ms(attempt) do
    base = :math.pow(2, attempt) * 500
    jitter = :rand.uniform(200)
    round(base + jitter)
  end

  @spec generate_idempotency_key() :: String.t()
  defp generate_idempotency_key do
    16
    |> :crypto.strong_rand_bytes()
    |> Base.hex_encode32(case: :lower)
  end

  @spec result_status({:ok, term()} | {:error, Error.t()}) :: atom() | integer()
  defp result_status({:ok, _body}), do: :ok
  defp result_status({:error, %Error{status: status}}) when is_integer(status), do: status
  defp result_status({:error, _err}), do: :error
end
