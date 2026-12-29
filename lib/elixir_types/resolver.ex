defmodule ElixirTypes.Resolver do
  @moduledoc """
  Supplies remote function exports and signatures to the type checker.

  During compilation the checker reads exports from `Module.ParallelChecker`.
  A resolver answers the same question outside a compilation. The callback
  follows the `Module.ParallelChecker.fetch_export/5` contract of the vendored
  snapshot.
  """

  @type mode :: :elixir | :erlang | :protocol
  @type signature :: {:infer | :strong, [term()] | nil, [{[term()], term()}]} | :none

  @typedoc "A resolver module and its state."
  @type t :: {module(), term()}

  @callback fetch_export(
              state :: term(),
              module(),
              function :: atom(),
              arity(),
              force? :: boolean()
            ) ::
              {:ok, mode(), deprecated :: binary() | nil, signature()}
              | :badmodule
              | {:badfunction, mode()}

  @doc false
  @spec to_cache(t()) :: term()
  def to_cache({resolver, state}) when is_atom(resolver), do: {__MODULE__, resolver, state}
end
