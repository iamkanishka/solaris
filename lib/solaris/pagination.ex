defmodule Solaris.Pagination do
  @moduledoc """
  Cursor-based pagination helpers for Solaris API list endpoints.

  Solaris uses cursor pagination. Paginated responses include a `meta` object
  with `next_page` and `previous_page` cursor strings.

  ## Usage

      # Single page
      {:ok, body} = Solaris.Onboarding.Persons.list(per_page: 25)
      page = Solaris.Pagination.from_response(body)
      IO.inspect(page.data)        # list of persons
      IO.inspect(page.next_cursor) # nil or cursor string

      # Lazy stream of all items across all pages
      Solaris.Pagination.stream(fn cursor ->
        Solaris.Onboarding.Persons.list(after: cursor, per_page: 100)
        |> case do
          {:ok, body} -> {:ok, Solaris.Pagination.from_response(body)}
          err -> err
        end
      end)
      |> Stream.each(&process/1)
      |> Stream.run()

      # Collect all into memory
      {:ok, all} = Solaris.Pagination.all(fn cursor ->
        Solaris.Onboarding.Persons.list(after: cursor)
        |> case do
          {:ok, body} -> {:ok, Solaris.Pagination.from_response(body)}
          err -> err
        end
      end)
  """

  @type page_opts :: [
          page: pos_integer(),
          per_page: pos_integer(),
          after: String.t() | nil,
          before: String.t() | nil
        ]

  @type t :: %__MODULE__{
          data: [map()],
          meta: map(),
          next_cursor: String.t() | nil,
          prev_cursor: String.t() | nil,
          total: integer() | nil
        }

  defstruct data: [],
            meta: %{},
            next_cursor: nil,
            prev_cursor: nil,
            total: nil

  @doc """
  Parses a raw Solaris paginated response body into a `%Solaris.Pagination{}` struct.

  Accepts the decoded JSON body map. Falls back gracefully if the response is
  a plain list (some endpoints skip the wrapper).
  """
  @spec from_response(map() | [map()] | term()) :: t() | term()
  def from_response(%{"data" => data, "meta" => meta}) do
    %__MODULE__{
      data: data,
      meta: meta,
      next_cursor: Map.get(meta, "next_page"),
      prev_cursor: Map.get(meta, "previous_page"),
      total: Map.get(meta, "total")
    }
  end

  def from_response(data) when is_list(data) do
    %__MODULE__{data: data, meta: %{}}
  end

  def from_response(other), do: other

  @doc """
  Converts page options into query parameters for a Solaris list request.

  Filters out `nil` values automatically.

  ## Examples

      Pagination.to_query(page: 2, per_page: 50)
      # => [page: 2, per_page: 50]

      Pagination.to_query(after: "cursor_abc", per_page: 100, before: nil)
      # => [after: "cursor_abc", per_page: 100]
  """
  @spec to_query(page_opts()) :: keyword()
  def to_query(opts) do
    opts
    |> Keyword.take([:page, :per_page, :after, :before])
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
  end

  @doc """
  Returns a lazy `Stream` that auto-paginates through all results.

  `fetch_fn` receives a cursor (`nil` for the first page) and must return
  `{:ok, %Solaris.Pagination{}}` or `{:error, reason}`.

  The stream halts automatically when `next_cursor` is `nil`.
  Raises on fetch errors to surface them through `Stream.run/1` or `Enum.to_list/1`.
  """
  @spec stream((String.t() | nil -> {:ok, t()} | {:error, term()})) :: Enumerable.t()
  def stream(fetch_fn) do
    Stream.resource(
      fn -> :first end,
      &do_stream_next(&1, fetch_fn),
      fn _acc -> :ok end
    )
  end

  @doc """
  Fetches **all pages** and returns all items in a single list.

  Uses `stream/1` internally. For large datasets, prefer `stream/1` to avoid
  loading everything into memory at once.
  """
  @spec all((String.t() | nil -> {:ok, t()} | {:error, term()})) ::
          {:ok, [map()]} | {:error, term()}
  def all(fetch_fn) do
    items = fetch_fn |> stream() |> Enum.to_list()
    {:ok, items}
  rescue
    e in RuntimeError -> {:error, e.message}
    e in [ArgumentError, FunctionClauseError, KeyError] -> {:error, Exception.message(e)}
  end

  # ── Private ───────────────────────────────────────────────────────────────

  @spec do_stream_next(
          :first | :done | String.t(),
          (String.t() | nil -> {:ok, t()} | {:error, term()})
        ) :: {[map()], :done | String.t()} | {:halt, :done}
  defp do_stream_next(:done, _fetch_fn), do: {:halt, :done}

  defp do_stream_next(state, fetch_fn) do
    cursor = if state == :first, do: nil, else: state

    case fetch_fn.(cursor) do
      {:ok, %__MODULE__{data: data, next_cursor: next_cursor}} ->
        next = if next_cursor, do: next_cursor, else: :done
        {data, next}

      {:ok, raw} when is_map(raw) ->
        page = from_response(raw)
        next = if page.next_cursor, do: page.next_cursor, else: :done
        {page.data, next}

      {:error, reason} ->
        raise "Solaris.Pagination.stream/1 fetch error: #{inspect(reason)}"
    end
  end
end
