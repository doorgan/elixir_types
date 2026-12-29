defmodule ElixirTypes.Inference do
  @moduledoc false

  # Runs the vendored checker over the definitions a module stores in its
  # debug info. The compiler runs the same passes over the same definitions,
  # and its warnings were already reported when the module was compiled.

  alias ElixirTypes.{Cache, CompilerSnapshot, Resolver}
  alias ElixirTypes.Vendored.Elixir1_20.CompilerSupport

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
        with {:ok, {^module, [debug_info: {:debug_info_v1, backend, data}]}} <-
               :beam_lib.chunks(binary, [:debug_info]),
             {:ok, map} <- backend.debug_info(:elixir_v1, module, data, []) do
          {:ok, %{map | definitions: Enum.map(map.definitions, &upgrade_definition/1)}, md5}
        else
          _ -> {:error, :no_debug_info}
        end
      end)
    else
      _ -> {:error, :module_not_found}
    end
  end

  defp upgrade_definition({fun_arity, kind, meta, clauses}),
    do: {fun_arity, kind, meta, Enum.map(clauses, &CompilerSupport.upgrade_clause/1)}

  @doc """
  Return the signatures of the public functions and the local signatures of
  every definition, as the checker infers them for the whole module.
  """
  @spec infer_module(map(), binary(), keyword()) :: {map(), map()}
  def infer_module(map, md5, options) do
    Cache.fetch(Keyword.get(options, :cache), {:inference, map.module}, md5, fn ->
      with_resolver(options, fn resolver ->
        {result, _diagnostics} =
          CompilerSupport.query(fn ->
            CompilerSnapshot.infer_module(
              map.module,
              map.file,
              map.attributes,
              map.definitions,
              env(map),
              {nil, Resolver.to_cache(resolver)}
            )
          end)

        result
      end)
    end)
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
    with_resolver(options, fn resolver ->
      {result, _diagnostics} =
        CompilerSupport.query(fn ->
          case CompilerSnapshot.infer_clause(
                 map.module,
                 map.file,
                 map.attributes,
                 map.definitions,
                 env(map),
                 {nil, Resolver.to_cache(resolver)},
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

      result
    end)
  end

  @doc false
  @spec with_resolver(keyword(), (ElixirTypes.Resolver.t() -> result)) :: result
        when result: term()
  def with_resolver(options, fun) do
    case Keyword.fetch(options, :resolver) do
      {:ok, resolver} ->
        fun.(resolver)

      :error ->
        resolver = Resolver.Code.new()

        try do
          fun.(resolver)
        after
          Resolver.Code.delete(resolver)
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
