defmodule ElixirTypes.Inference do
  @moduledoc false

  # Runs the vendored checker over the definitions a module stores in its
  # debug info. The compiler runs the same passes over the same definitions,
  # and its warnings were already reported when the module was compiled.

  alias ElixirTypes.{Cache, CompilerSnapshot}
  alias ElixirTypes.Vendored.CompilerSupport

  @type error :: :module_not_found | :no_debug_info

  @doc """
  Return the definitions a module stores in its debug info and the MD5 of
  its BEAM.
  """
  @spec debug_info(module(), keyword()) :: {:ok, map(), binary()} | {:error, error()}
  def debug_info(module, options) do
    with {^module, binary, _filename} <- :code.get_object_code(module),
         {:ok, {^module, md5}} <- :beam_lib.md5(binary) do
      Cache.fetch(Keyword.get(options, :cache), {:debug_info, module}, md5, fn ->
        with {:ok, map} <- stored_debug_info(module, binary) do
          {:ok, %{map | definitions: Enum.map(map.definitions, &upgrade_definition/1)}, md5}
        end
      end)
    else
      _ -> {:error, :module_not_found}
    end
  end

  @doc """
  Return the debug info in the BEAM of a module, with the definitions as the
  compiler stored them.
  """
  @spec stored_debug_info(module(), binary()) :: {:ok, map()} | {:error, :no_debug_info}
  def stored_debug_info(module, binary) do
    with {:ok, {^module, [debug_info: {:debug_info_v1, backend, data}]}} <-
           :beam_lib.chunks(binary, [:debug_info]),
         {:ok, map} <- backend.debug_info(:elixir_v1, module, data, []) do
      {:ok, map}
    else
      _ -> {:error, :no_debug_info}
    end
  end

  @doc """
  Return a stored definition with the metadata that the checker reads.
  """
  @spec upgrade_definition(tuple()) :: tuple()
  def upgrade_definition({fun_arity, kind, meta, clauses}),
    do: {fun_arity, kind, meta, Enum.map(clauses, &CompilerSupport.upgrade_clause/1)}

  @doc """
  Return the signatures of the public functions and the local signatures of
  every definition, as the checker infers them for the whole module.
  """
  @spec infer_module(map(), binary(), keyword()) :: {map(), map()}
  def infer_module(map, md5, options) do
    Cache.fetch(Keyword.get(options, :cache), {:inference, map.module}, md5, fn ->
      with_signatures(options, &infer_module(map, &1))
    end)
  end

  @doc """
  Infer the module with the signatures of other modules kept in `signatures`,
  the signatures table of a cache.
  """
  @spec infer_module(map(), :ets.tid()) :: {map(), map()}
  def infer_module(map, signatures) do
    CompilerSnapshot.infer_module(
      map.module,
      map.file,
      map.attributes,
      map.definitions,
      env(map),
      {nil, signatures}
    )
  end

  @doc """
  Infer one function of a module and the local functions it calls, with the
  signatures of other modules kept in `signatures`.

  `find_def` returns a definition of the module, and `find_sig` returns the
  local signature of a definition from an earlier call.
  """
  @spec infer_function(map(), fun(), fun(), :ets.tid(), {atom(), arity()}) ::
          {:ok, term(), map()} | :cycle
  def infer_function(map, find_def, find_sig, signatures, fun_arity) do
    CompilerSnapshot.infer_function(
      map.module,
      map.file,
      map.attributes,
      find_def,
      find_sig,
      env(map),
      {nil, signatures},
      fun_arity
    )
  end

  @doc """
  Check one clause of `map.definitions` and run `fun` with the stack and the
  context after its body. The context holds every variable of the clause,
  including those of the scopes the clause leaves.

  `local_sigs` are the local signatures other definitions resolve to, as
  `infer_module/3` returns them.
  """
  @spec infer_clause(map(), map(), {atom(), arity()}, non_neg_integer(), keyword(), fun) ::
          term()
        when fun: (map(), map() -> term())
  def infer_clause(map, local_sigs, fun_arity, index, options, fun) do
    with_signatures(options, fn signatures ->
      case CompilerSnapshot.infer_clause(
             map.module,
             map.file,
             map.attributes,
             map.definitions,
             env(map),
             {nil, signatures},
             fun_arity,
             index,
             local_sigs
           ) do
        {:ok, stack, context, observed} ->
          fun.(stack, %{context | vars: Map.merge(observed, context.vars)})

        {:error, reason} ->
          {:error, reason}
      end
    end)
  end

  # A call without a cache keeps the signatures of other modules until it ends.
  defp with_signatures(options, fun) do
    case Keyword.fetch(options, :cache) do
      {:ok, %Cache{signatures: signatures}} ->
        fun.(signatures)

      :error ->
        cache = Cache.new()

        try do
          fun.(cache.signatures)
        after
          Cache.delete(cache)
        end
    end
  end

  # The env has no module: inside the module, the compiler reads structs from
  # the open module data tables, which exist only during its compilation.
  # Outside it, structs come from the loaded module.
  defp env(map) do
    Code.ensure_loaded(map.module)
    CompilerSupport.new_env(nil, map.file)
  end
end
