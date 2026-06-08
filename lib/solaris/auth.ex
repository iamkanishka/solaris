defmodule Solaris.Auth do
  @moduledoc """
  OAuth2 client-credentials token manager.

  Fetches a Bearer token from the Solaris OAuth2 endpoint, caches it in
  `:persistent_term` for zero-serialization reads, and proactively refreshes
  it 60 seconds before expiry via an internal timer.

  Started automatically by Solaris.Application. All Solaris API calls go
  through `get_token/0` which returns the cached token if still valid.

  ## Caching strategy

  Tokens are stored under a single `:persistent_term` key. Reads are
  O(1) with no GenServer round-trip in the hot path. Only cache misses and
  forced refreshes serialise through the GenServer.
  """

  use GenServer

  require Logger

  alias Solaris.Config

  @token_key :solaris_oauth_token
  # Refresh this many seconds before the token actually expires
  @refresh_buffer_seconds 60
  # Minimum refresh interval regardless of expiry
  @min_refresh_seconds 10

  # State type aliases used to give Dialyzer precise per-phase information.
  # Before the first token fetch, :timer is nil (init_state).
  # After any fetch, :timer is always a live reference (running_state).
  # Callback specs use running_state() so Dialyzer can verify each clause.
  @typep init_state :: %{timer: nil}
  @typep running_state :: %{timer: reference()}
  @typep state :: init_state() | running_state()

  # ── Public API ────────────────────────────────────────────────────────────

  @doc false
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Returns a valid Bearer access token.

  Reads from the `:persistent_term` cache when possible (no GenServer call).
  Falls back to a synchronous token fetch on cache miss or near-expiry.
  """
  @spec get_token() :: {:ok, String.t()} | {:error, term()}
  def get_token do
    case cached_token() do
      {:ok, token} -> {:ok, token}
      :miss -> GenServer.call(__MODULE__, :fetch_token, 15_000)
    end
  end

  @doc "Force-refreshes the access token regardless of cache state."
  @spec refresh_token() :: {:ok, String.t()} | {:error, term()}
  def refresh_token do
    GenServer.call(__MODULE__, :refresh_token, 15_000)
  end

  # ── GenServer callbacks ───────────────────────────────────────────────────

  @impl GenServer
  @spec init(keyword()) :: {:ok, init_state(), {:continue, :fetch_token}}
  def init(_opts) do
    {:ok, %{timer: nil}, {:continue, :fetch_token}}
  end

  @impl GenServer
  @spec handle_continue(:fetch_token, state()) :: {:noreply, running_state()}
  def handle_continue(:fetch_token, state) do
    case do_fetch_token() do
      {:ok, token, expires_in} ->
        store_token(token, expires_in)
        timer = schedule_refresh(expires_in)
        {:noreply, %{state | timer: timer}}

      {:error, reason} ->
        Logger.warning("[Solaris.Auth] Initial token fetch failed: #{inspect(reason)}")
        timer = Process.send_after(self(), :retry_fetch, 5_000)
        {:noreply, %{state | timer: timer}}
    end
  end

  @impl GenServer
  @spec handle_call(:fetch_token | :refresh_token, GenServer.from(), running_state()) ::
          {:reply, {:ok, String.t()} | {:error, term()}, running_state()}
  def handle_call(:fetch_token, _from, state) do
    case cached_token() do
      {:ok, token} ->
        {:reply, {:ok, token}, state}

      :miss ->
        {reply, new_state} = do_fetch_and_store(state)
        {:reply, reply, new_state}
    end
  end

  def handle_call(:refresh_token, _from, state) do
    {reply, new_state} = do_fetch_and_store(state)
    {:reply, reply, new_state}
  end

  @impl GenServer
  @spec handle_info(:refresh | :retry_fetch, running_state()) :: {:noreply, running_state()}
  def handle_info(:refresh, state) do
    Logger.debug("[Solaris.Auth] Proactively refreshing OAuth token")
    {_reply, new_state} = do_fetch_and_store(state)
    {:noreply, new_state}
  end

  def handle_info(:retry_fetch, state) do
    # Retry the initial token fetch after a startup failure.
    # Inlined (not delegated to handle_continue) so Dialyzer can verify
    # the return type independently for each clause.
    case do_fetch_token() do
      {:ok, token, expires_in} ->
        store_token(token, expires_in)
        timer = schedule_refresh(expires_in)
        {:noreply, %{state | timer: timer}}

      {:error, reason} ->
        Logger.warning("[Solaris.Auth] Retry token fetch failed: #{inspect(reason)}")
        timer = Process.send_after(self(), :retry_fetch, 5_000)
        {:noreply, %{state | timer: timer}}
    end
  end

  # ── Private ───────────────────────────────────────────────────────────────

  @spec do_fetch_and_store(running_state()) ::
          {{:ok, String.t()} | {:error, term()}, running_state()}
  defp do_fetch_and_store(state) do
    if state.timer, do: Process.cancel_timer(state.timer)

    case do_fetch_token() do
      {:ok, token, expires_in} ->
        store_token(token, expires_in)
        timer = schedule_refresh(expires_in)
        {{:ok, token}, %{state | timer: timer}}

      {:error, reason} ->
        Logger.warning("[Solaris.Auth] Token refresh failed: #{inspect(reason)}")
        timer = schedule_refresh(@min_refresh_seconds)
        {{:error, reason}, %{state | timer: timer}}
    end
  end

  @spec do_fetch_token() :: {:ok, String.t(), pos_integer()} | {:error, term()}
  defp do_fetch_token do
    cfg = Config.get()

    if is_nil(cfg.client_id) or is_nil(cfg.client_secret) do
      {:error, :missing_credentials}
    else
      fetch_from_api(cfg)
    end
  end

  @spec fetch_from_api(Config.t()) :: {:ok, String.t(), pos_integer()} | {:error, term()}
  defp fetch_from_api(cfg) do
    url = Config.base_url() <> "/oauth2/token"

    body =
      URI.encode_query(%{
        "grant_type" => "client_credentials",
        "client_id" => cfg.client_id,
        "client_secret" => cfg.client_secret
      })

    case Req.post(url,
           body: body,
           headers: [{"content-type", "application/x-www-form-urlencoded"}],
           receive_timeout: 10_000
         ) do
      {:ok, %{status: 200, body: %{"access_token" => token, "expires_in" => expires_in}}} ->
        {:ok, token, expires_in}

      {:ok, %{status: status, body: resp_body}} ->
        Logger.error("[Solaris.Auth] Token request failed: HTTP #{status} #{inspect(resp_body)}")
        {:error, {:http_error, status, resp_body}}

      {:error, reason} ->
        Logger.error("[Solaris.Auth] Token request error: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @spec store_token(String.t(), pos_integer()) :: :ok
  defp store_token(token, expires_in) do
    expires_at = System.system_time(:second) + expires_in
    :persistent_term.put(@token_key, {token, expires_at})
    :ok
  end

  @spec cached_token() :: {:ok, String.t()} | :miss
  defp cached_token do
    case :persistent_term.get(@token_key, nil) do
      {token, expires_at} ->
        if System.system_time(:second) < expires_at - @refresh_buffer_seconds do
          {:ok, token}
        else
          :miss
        end

      nil ->
        :miss
    end
  end

  @spec schedule_refresh(pos_integer()) :: reference()
  defp schedule_refresh(expires_in) do
    refresh_after = max(expires_in - @refresh_buffer_seconds, @min_refresh_seconds)
    Process.send_after(self(), :refresh, refresh_after * 1_000)
  end
end
