defmodule ElixirTypes.Cache do
  @moduledoc """
  Keeps what the queries compute between calls.

  The cache keeps parsed sources, keyed by file and content MD5, the decoded
  debug info and whole-module inference of compiled modules, keyed by BEAM
  MD5, and the signatures of the modules the checked code calls. The cache
  is two ETS tables owned by the caller:

      cache = ElixirTypes.Cache.new()
      ElixirTypes.signature(MyApp.Worker, :run, 1, cache: cache)
      ElixirTypes.type_at(source, 12, 5, file: path, cache: cache)
      ElixirTypes.Cache.delete(cache)

  Call `forget/2` for a module that was compiled again, so its signatures
  are read again.
  """

  alias ElixirTypes.Exports

  @enforce_keys [:table, :signatures]
  defstruct [:table, :signatures]

  @type t :: %__MODULE__{table: :ets.tid(), signatures: :ets.tid()}

  @spec new() :: t()
  def new do
    options = [:set, :public, read_concurrency: true]
    %__MODULE__{table: :ets.new(__MODULE__, options), signatures: :ets.new(__MODULE__, options)}
  end

  @spec delete(t()) :: true
  def delete(%__MODULE__{table: table, signatures: signatures}) do
    :ets.delete(table)
    :ets.delete(signatures)
  end

  @doc """
  Forget the signatures of `module`, for a module that was compiled again or
  removed.
  """
  @spec forget(t(), module()) :: true
  def forget(%__MODULE__{signatures: signatures}, module), do: Exports.forget(signatures, module)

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
