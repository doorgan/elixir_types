defmodule ElixirTypes.Inference do
  @moduledoc false

  # Runs the vendored checker over the definitions a module stores in its
  # debug info. The compiler runs the same passes over the same definitions,
  # and its warnings were already reported when the module was compiled.

  alias ElixirTypes.{Cache, CompilerSnapshot}
  alias ElixirTypes.Vendored.CompilerSupport

  @type error :: :module_not_found | :no_debug_info

  @doc """
  Return the module, file and attributes that a module stores in its debug
  info. Its definitions are read with `definition/3` and `definitions/2`.

  A cache keeps them until `ElixirTypes.Cache.forget/2` is called for the
  module.
  """
  @spec compiled(module(), keyword()) :: {:ok, map()} | {:error, error()}
  def compiled(module, options) do
    cache = Keyword.get(options, :cache)

    with nil <- Cache.get(cache, {:compiled, module}),
         {:ok, map} <- read(module) do
      keep(cache, map)
    end
  end

  defp read(module) do
    with {^module, binary, _filename} <- :code.get_object_code(module),
         {:ok, map} <- stored_debug_info(module, binary) do
      {:ok, %{map | definitions: Enum.map(map.definitions, &upgrade_definition/1)}}
    else
      {:error, :no_debug_info} -> {:error, :no_debug_info}
      _ -> {:error, :module_not_found}
    end
  end

  defp keep(nil, map), do: {:ok, map}

  # Each definition has its own row, so a query copies only the ones it reads
  defp keep(%Cache{table: table} = cache, map) do
    rows =
      for definition <- map.definitions,
          do: {{:definition, map.module, elem(definition, 0)}, definition}

    :ets.insert(table, rows)

    compiled = %{
      module: map.module,
      file: map.file,
      attributes: map.attributes,
      names: Enum.map(map.definitions, &elem(&1, 0))
    }

    Cache.put(cache, {:compiled, map.module}, {:ok, compiled})
    {:ok, compiled}
  end

  @doc """
  Return one definition of a module from `compiled/2`, or `false`.
  """
  @spec definition(map(), {atom(), arity()}, keyword()) :: tuple() | false
  def definition(%{definitions: definitions}, fun_arity, _options),
    do: List.keyfind(definitions, fun_arity, 0, false)

  def definition(%{module: module}, fun_arity, options),
    do: Cache.get(Keyword.get(options, :cache), {:definition, module, fun_arity}) || false

  @doc """
  Return every definition of a module from `compiled/2`.
  """
  @spec definitions(map(), keyword()) :: [tuple()]
  def definitions(%{definitions: definitions}, _options), do: definitions

  def definitions(%{names: names} = compiled, options),
    do: Enum.map(names, &definition(compiled, &1, options))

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
  @spec infer_module(map(), keyword()) :: {map(), map()}
  def infer_module(%{module: module} = compiled, options) do
    cache = Keyword.get(options, :cache)

    Cache.fetch(cache, {:inference, module}, fn ->
      {signatures, _local_sigs} =
        result =
        with_signatures(options, fn signatures ->
          CompilerSnapshot.infer_module(
            module,
            compiled.file,
            compiled.attributes,
            definitions(compiled, options),
            env(compiled),
            {nil, signatures}
          )
        end)

      for {fun_arity, signature} <- signatures,
          do: Cache.put(cache, {:signature, module, fun_arity}, signature)

      result
    end)
  end

  @doc """
  Return the signature that the module inference gives a public function.
  """
  @spec signature(map(), {atom(), arity()}, keyword()) :: {:ok, term()} | {:error, :no_signature}
  def signature(%{module: module} = compiled, fun_arity, options) do
    kept = Cache.get(Keyword.get(options, :cache), {:signature, module, fun_arity})

    case kept || compiled |> infer_module(options) |> elem(0) |> Map.get(fun_arity) do
      nil -> {:error, :no_signature}
      signature -> {:ok, signature}
    end
  end

  @doc """
  Infer the definitions of `roots`, which has the order of the module
  inference, until `fun_arity` has a signature and `halt?` returns true.
  """
  @spec infer_until(map(), list(), fun(), fun(), :ets.tid(), {atom(), arity()}, (-> boolean())) ::
          {map(), map()}
  def infer_until(map, roots, find_def, find_sig, signatures, fun_arity, halt?) do
    CompilerSnapshot.infer_until(
      map.module,
      map.file,
      map.attributes,
      roots,
      find_def,
      find_sig,
      env(map),
      {nil, signatures},
      fun_arity,
      halt?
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
  Check one clause of the definition `fun_arity` and run `fun` with the
  stack and the context after its body. The context holds every variable of
  the clause, including those of the scopes the clause leaves.

  `find_def` returns a definition of the module. `compiled` is the result of
  `compiled/2` or `nil`. The local signatures of the definitions that the
  clause calls are kept for a compiled module.
  """
  @spec infer_clause(
          map(),
          ({atom(), arity()} -> tuple() | false),
          map() | nil,
          {atom(), arity()},
          non_neg_integer(),
          keyword(),
          fun
        ) ::
          term()
        when fun: (map(), map() -> term())
  # credo:disable-for-next-line Credo.Check.Refactor.FunctionArity
  def infer_clause(module, find_def, compiled, fun_arity, index, options, fun) do
    cache = Keyword.get(options, :cache)

    with_signatures(options, fn signatures ->
      known = if compiled, do: Cache.get(cache, {:local_sigs, module.module}) || %{}, else: %{}

      case clause(module, find_def, known, fun_arity, index, signatures) do
        # Local functions that call each other need the order of the module inference
        {:ok, _stack, _context, _observed, true} when compiled != nil ->
          {_signatures, local_sigs} = infer_module(compiled, options)
          Cache.put(cache, {:local_sigs, module.module}, local_sigs)

          {:ok, stack, context, observed, _cycle?} =
            clause(module, find_def, local_sigs, fun_arity, index, signatures)

          fun.(stack, %{context | vars: Map.merge(observed, context.vars)})

        {:ok, stack, context, observed, _cycle?} ->
          if compiled, do: keep_local_sigs(cache, module.module, known, context.local_sigs)
          fun.(stack, %{context | vars: Map.merge(observed, context.vars)})

        {:error, reason} ->
          {:error, reason}
      end
    end)
  end

  defp keep_local_sigs(cache, module, known, local_sigs) do
    inferred = for {_, {_, _, _}} = local_sig <- local_sigs, into: known, do: local_sig
    if inferred != known, do: Cache.put(cache, {:local_sigs, module}, inferred)
  end

  defp clause(module, find_def, local_sigs, fun_arity, index, signatures) do
    CompilerSnapshot.infer_clause(
      module.module,
      module.file,
      module.attributes,
      find_def,
      env(module),
      {nil, signatures},
      fun_arity,
      index,
      local_sigs
    )
  end

  # A call without a cache keeps the signatures of other modules until it ends.
  defp with_signatures(options, fun) do
    case Keyword.fetch(options, :cache) do
      {:ok, %Cache{signatures: signatures}} ->
        ElixirTypes.Exports.keep_debug_info(fn -> fun.(signatures) end)

      :error ->
        cache = Cache.new()

        try do
          ElixirTypes.Exports.keep_debug_info(fn -> fun.(cache.signatures) end)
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
