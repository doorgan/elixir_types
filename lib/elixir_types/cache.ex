defmodule ElixirTypes.Cache do
  @moduledoc """
  Keeps the work of `ElixirTypes.signature/4` and `ElixirTypes.type_at/4`
  between calls.

  By default every call parses the source and infers the modules it depends
  on from scratch. If you make many calls, like an editor does, create a
  cache and pass it along:

      iex> cache = ElixirTypes.Cache.new()
      iex> source = "count = length([1, 2])\\ncount\\n"
      iex> {:ok, found} = ElixirTypes.type_at(source, 2, 1, file: "script.exs", cache: cache)
      iex> found.type
      #ElixirTypes.Type<integer()>
      iex> {:ok, signature} = ElixirTypes.signature(String, :to_integer, 1, cache: cache)
      iex> [{[argument], result}] = signature.clauses
      iex> {to_string(argument), to_string(result)}
      {"binary()", "integer()"}
      iex> ElixirTypes.Cache.delete(cache)
      true

  The cache keeps:

  * the parsed sources, by file name. A source with new contents is parsed
    again.
  * the debug info and the inferred signatures of compiled modules. A module
    with a new BEAM file is inferred again.
  * the signatures of the functions that the checked code calls in other
    modules. Call `forget/2` when one of those modules is compiled again.

  The cache is owned by the process that creates it, and other processes can
  use it.
  """

  alias ElixirTypes.Exports

  @enforce_keys [:table, :signatures]
  defstruct [:table, :signatures]

  @type t :: %__MODULE__{table: :ets.tid(), signatures: :ets.tid()}

  @doc """
  Creates a cache.

  The cache lives until the process that created it exits, or until
  `delete/1` is called.

      iex> cache = ElixirTypes.Cache.new()
      iex> {:ok, _signature} = ElixirTypes.signature(Atom, :to_string, 1, cache: cache)
      iex> ElixirTypes.Cache.delete(cache)
      true

  """
  @spec new() :: t()
  def new do
    options = [:set, :public, read_concurrency: true]
    %__MODULE__{table: :ets.new(__MODULE__, options), signatures: :ets.new(__MODULE__, options)}
  end

  @doc """
  Deletes the cache and frees its memory.
  """
  @spec delete(t()) :: true
  def delete(%__MODULE__{table: table, signatures: signatures}) do
    :ets.delete(table)
    :ets.delete(signatures)
  end

  @doc """
  Forgets the signatures of `module`.

  Call it when a module is compiled again or removed, so the next call reads
  the signatures of its functions from the new BEAM file:

      iex> cache = ElixirTypes.Cache.new()
      iex> {:ok, _found} = ElixirTypes.type_at("uri = URI.parse(\\"/\\")\\nuri\\n", 2, 1, cache: cache)
      iex> ElixirTypes.Cache.forget(cache, URI)
      true

  """
  @spec forget(t(), module()) :: true
  def forget(%__MODULE__{signatures: signatures}, module), do: Exports.forget(signatures, module)

  @doc """
  Infers the signatures of the public functions of `modules`, and of the
  functions that they call in other modules.

  Call it ahead of the first query on a module, for example when a file is
  opened, so the query finds the signatures in the cache:

      iex> cache = ElixirTypes.Cache.new()
      iex> ElixirTypes.Cache.warm(cache, [URI])
      :ok
      iex> {:ok, signature} = ElixirTypes.signature(URI, :to_string, 1, cache: cache, sources: [:cache])
      iex> signature.source
      :cache
      iex> ElixirTypes.Cache.delete(cache)
      true

  """
  @spec warm(t(), [module()]) :: :ok
  def warm(%__MODULE__{signatures: signatures}, modules), do: Exports.warm(signatures, modules)

  @doc false
  @spec fetch(t() | nil, term(), binary(), (-> result)) :: result when result: term()
  def fetch(nil, _key, _md5, fun), do: fun.()

  def fetch(%__MODULE__{table: table}, key, md5, fun) do
    case :ets.lookup(table, key) do
      [{^key, ^md5, result}] ->
        result

      _ ->
        result = fun.()
        :ets.insert(table, {key, md5, result})
        result
    end
  end

  @doc false
  @spec put(t() | nil, term(), binary(), term()) :: true
  def put(nil, _key, _md5, _result), do: true

  def put(%__MODULE__{table: table}, key, md5, result),
    do: :ets.insert(table, {key, md5, result})
end
