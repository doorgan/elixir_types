defmodule ElixirTypes.Cache do
  @moduledoc """
  Keeps parsed sources and module inference between queries.

  The cache keeps parsed sources, keyed by file and content MD5, and the
  decoded debug info and whole-module inference of compiled modules, keyed
  by BEAM MD5. The cache is an ETS table owned by the caller:

      cache = ElixirTypes.Cache.new()
      ElixirTypes.signature(MyApp.Worker, :run, 1, cache: cache)
      ElixirTypes.type_at(source, 12, 5, file: path, cache: cache)
      ElixirTypes.Cache.delete(cache)

  The results also depend on the signatures the resolver returns for other
  modules. Create a new cache when those modules change.
  """

  @enforce_keys [:table]
  defstruct [:table]

  @type t :: %__MODULE__{table: :ets.tid()}

  @spec new() :: t()
  def new do
    %__MODULE__{table: :ets.new(__MODULE__, [:set, :public, read_concurrency: true])}
  end

  @spec delete(t()) :: true
  def delete(%__MODULE__{table: table}), do: :ets.delete(table)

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
end
