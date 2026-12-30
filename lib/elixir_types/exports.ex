# SPDX-License-Identifier: Apache-2.0
# SPDX-FileCopyrightText: 2021 The Elixir Team
# SPDX-FileCopyrightText: 2012 Plataformatec
#
# Parts are derived from Module.ParallelChecker of Elixir v1.20.0.

defmodule ElixirTypes.Exports do
  @moduledoc false

  # Gives the checker the exports and signatures of the modules on the code
  # path, as Module.ParallelChecker does during a compilation.
  #
  # Signatures come from the `ExCk` chunk when its checker version is the
  # vendored one. A module compiled by another Elixir version has no such
  # chunk, and the signature of a function is inferred from its debug info
  # when the checker asks for it. Erlang modules resolve to their exports
  # without a signature.
  #
  # The table is the signatures table of an `ElixirTypes.Cache`.

  alias ElixirTypes.CompilerSnapshot
  alias ElixirTypes.Inference
  alias ElixirTypes.Vendored.CompilerSupport

  @inferring {__MODULE__, :inferring}
  @met {__MODULE__, :met}
  @unsettled {__MODULE__, :unsettled}
  @rounds {__MODULE__, :rounds}
  @changed {__MODULE__, :changed}
  @debug_info {__MODULE__, :debug_info}

  # A signature that changes in every round stops here
  @max_rounds 10

  @spec forget(:ets.tid(), module()) :: true
  def forget(table, module) do
    :ets.match_delete(table, {{module, :_}, :_, :_})
    :ets.match_delete(table, {{module, :_, :_}, :_})
    :ets.delete(table, module)
  end

  @spec fetch_export(:ets.tid(), module(), atom(), arity(), boolean()) ::
          {:ok, :elixir | :erlang | :protocol, binary() | nil, term()}
          | :badmodule
          | {:badfunction, :elixir | :erlang | :protocol}
  def fetch_export(table, module, function, arity, _force?) do
    if Process.get(@debug_info) do
      export(table, module, function, arity)
    else
      keep_debug_info(fn -> export(table, module, function, arity) end)
    end
  end

  @doc """
  Return the signature of an export that the table holds.
  """
  @spec cached(:ets.tid(), module(), atom(), arity()) ::
          {:ok, term()}
          | {:error, :module_not_found | :undefined_function | :no_signature | :not_inferred}
  def cached(table, module, function, arity) do
    case :ets.lookup(table, {module, {function, arity}}) do
      [{_key, _reason, :pending}] -> {:error, :not_inferred}
      [{_key, _reason, :none}] -> {:error, :no_signature}
      [{_key, _reason, signature}] -> {:ok, signature}
      [] -> {:error, missing(:ets.lookup(table, module))}
    end
  end

  defp missing([]), do: :not_inferred
  defp missing([{_module, :not_found}]), do: :module_not_found
  defp missing([{_module, _mode}]), do: :undefined_function

  @spec warm(:ets.tid(), [module()]) :: :ok
  def warm(table, modules) do
    keep_debug_info(fn ->
      for module <- modules,
          :ets.lookup(table, module) != [] or cache_module(table, module),
          [{function, arity}] <- :ets.match(table, {{module, :"$1"}, :_, :pending}) do
        export(table, module, function, arity)
      end
    end)

    :ok
  end

  defp export(table, module, function, arity) do
    case :ets.lookup(table, module) do
      [] ->
        cache_module(table, module)
        export(table, module, function, arity)

      [{_module, :not_found}] ->
        :badmodule

      [{_module, mode}] ->
        case :ets.lookup(table, {module, {function, arity}}) do
          [{_key, reason, signature}] ->
            {:ok, mode, reason, signature(table, module, {function, arity}, signature)}

          [] ->
            {:badfunction, mode}
        end
    end
  end

  @doc """
  Return the decoded `ExCk` chunk of `module` when it has the vendored checker version.
  """
  @spec checker_chunk(module()) :: {:ok, map()} | :error
  def checker_chunk(module) do
    checker_version = CompilerSnapshot.checker_version()

    with {^module, binary, _filename} <- :code.get_object_code(module),
         {:ok, {^module, [{~c"ExCk", chunk}]}} <- :beam_lib.chunks(binary, [~c"ExCk"]),
         {^checker_version, contents} <- :erlang.binary_to_term(chunk) do
      {:ok, contents}
    else
      _ -> :error
    end
  end

  # The functions that fill the table are derived from Module.ParallelChecker
  # of Elixir v1.20.0. The chunk comes first, then the loaded module, then
  # the exports chunk of the object code.
  defp cache_module(table, module) do
    case checker_chunk(module) do
      {:ok, contents} ->
        :ets.insert(table, {module, cache_chunk(table, module, contents)})

      :error ->
        if :erlang.module_loaded(module) do
          {mode, exports} = info_exports(module)
          pending = if mode == :erlang, do: [], else: pending(module) || []
          cache_info(table, module, mode, exports, info_deprecated(module), pending)
        else
          cache_object_code(table, module)
        end
    end
  end

  defp cache_object_code(table, module) do
    with {^module, binary, _filename} <- :code.get_object_code(module),
         {:ok, {^module, [exports: exports]}} <- :beam_lib.chunks(binary, [:exports]) do
      pending = pending(module)
      mode = if pending, do: :elixir, else: :erlang
      cache_info(table, module, mode, exports, %{}, pending || [])
    else
      _ -> :ets.insert(table, {module, :not_found})
    end
  end

  # A module without a chunk of the vendored version was compiled by
  # another Elixir version. The signature of a function is inferred from
  # the definitions in its debug info the first time the checker asks for it.
  defp pending(module) do
    case debug_info(module) do
      %{kinds: kinds} -> for {function_arity, :def} <- kinds, do: function_arity
      _ -> nil
    end
  end

  @doc """
  Run `fun` and keep the debug info of the modules it infers until it ends.
  """
  @spec keep_debug_info((-> result)) :: result when result: term()
  def keep_debug_info(fun) do
    if Process.get(@debug_info) do
      fun.()
    else
      Process.put(@debug_info, :ets.new(__MODULE__, [:set, :private]))

      try do
        fun.()
      after
        :ets.delete(Process.delete(@debug_info))
      end
    end
  end

  defp debug_info(module) do
    kept = Process.get(@debug_info)

    case :ets.lookup(kept, module) do
      [{_module, map}] ->
        map

      [] ->
        with {^module, binary, _filename} <- :code.get_object_code(module),
             {:ok, map} <- Inference.stored_debug_info(module, binary) do
          definitions =
            for definition <- map.definitions, do: {{module, elem(definition, 0)}, definition}

          kinds =
            for {function_arity, kind, _meta, _clauses} <- map.definitions,
                do: {function_arity, kind}

          map = %{module: module, file: map.file, attributes: map.attributes, kinds: kinds}
          :ets.insert(kept, [{module, map} | definitions])
          map
        end
    end
  end

  # A definition gets the metadata that the checker reads when it is first used.
  defp definition(module, function_arity) do
    kept = Process.get(@debug_info)

    case :ets.lookup(kept, {module, function_arity}) do
      [{_key, definition, :upgraded}] ->
        definition

      [{key, stored}] ->
        definition = Inference.upgrade_definition(stored)
        :ets.insert(kept, {key, definition, :upgraded})
        definition

      [] ->
        false
    end
  end

  # A function in progress resolves to the signature of its last round. When
  # a round changes one of these signatures, the function that started the
  # inference is inferred again, until they all stay the same, as the
  # signatures of a project do when it is compiled again. A signature
  # inferred from a function in progress holds only for that round, so the
  # table holds signatures inferred from complete ones.
  defp signature(_table, _module, _function_arity, signature) when signature != :pending,
    do: signature

  defp signature(table, module, function_arity, :pending) do
    key = {module, function_arity}
    inferring = Process.get(@inferring, [])

    cond do
      key in inferring or module in inferring ->
        meet([key])
        last_round(key)

      unsettled = Process.get(@unsettled, %{})[key] ->
        {signature, met} = unsettled
        meet(met)
        signature

      true ->
        map = debug_info(module)
        infer(table, map, function_arity, inferring, @max_rounds)
    end
  end

  defp infer(table, %{module: module} = map, function_arity, inferring, rounds) do
    outer_met = Process.put(@met, [])
    outer_changed = Process.put(@changed, false)
    {signatures, local_sigs} = infer_round(table, map, function_arity, inferring)

    inferred =
      Map.new(signatures, fn {function_arity, signature} ->
        {{module, function_arity}, signature}
      end)

    {own, met} =
      @met |> Process.get() |> Enum.uniq() |> Enum.split_with(&is_map_key(inferred, &1))

    # A signature that a function read in this round is different now
    own_changed? = Enum.any?(own, &(last_round(&1) != Map.fetch!(inferred, &1)))
    changed? = Process.get(@changed) or own_changed?

    depth = length(inferring)
    last_rounds = Map.new(inferred, fn {key, signature} -> {key, {signature, depth}} end)

    Process.put(@met, outer_met || [])
    Process.put(@changed, outer_changed || false)
    Process.put(@unsettled, unsettled_after(inferred, met))
    Process.put(@rounds, Map.merge(Process.get(@rounds, %{}), last_rounds))

    cond do
      met != [] ->
        meet(met)
        if changed?, do: Process.put(@changed, true)
        unsettled = Map.new(inferred, fn {key, signature} -> {key, {signature, met}} end)
        Process.put(@unsettled, Map.merge(Process.get(@unsettled), unsettled))
        Map.fetch!(signatures, function_arity)

      changed? and rounds > 1 ->
        infer(table, map, function_arity, inferring, rounds - 1)

      true ->
        settle(table, module, signatures, local_sigs, depth)
        Map.fetch!(signatures, function_arity)
    end
  end

  defp infer_round(table, %{module: module} = map, function_arity, inferring) do
    Process.put(@inferring, [{module, function_arity} | inferring])

    with :cycle <- infer_function(table, map, function_arity) do
      Process.put(@inferring, [module | inferring])
      infer_module(table, map, function_arity)
    end
  after
    Process.put(@inferring, inferring)
  end

  # The signatures inferred from these functions in progress now depend on
  # what these functions depend on.
  defp unsettled_after(inferred, met) do
    for {key, {signature, entry_met}} <- Process.get(@unsettled, %{}),
        {reads, entry_met} = Enum.split_with(entry_met, &is_map_key(inferred, &1)),
        entry_met = if(reads == [], do: entry_met, else: Enum.uniq(entry_met ++ met)),
        entry_met != [],
        into: %{},
        do: {key, {signature, entry_met}}
  end

  defp settle(table, module, signatures, local_sigs, depth) do
    last_rounds =
      for {_key, {_signature, entry_depth}} = entry <- Process.get(@rounds),
          entry_depth < depth,
          into: %{},
          do: entry

    Process.put(@rounds, last_rounds)

    Enum.each(local_sigs, fn {function_arity, local_sig} ->
      :ets.insert(table, {{module, :sig, function_arity}, local_sig})
    end)

    Enum.each(signatures, fn {function_arity, signature} ->
      :ets.update_element(table, {module, function_arity}, {3, signature})
    end)
  end

  defp last_round(key) do
    case Process.get(@rounds, %{}) do
      %{^key => {signature, _depth}} -> signature
      _ -> :none
    end
  end

  defp meet(in_progress), do: Process.put(@met, in_progress ++ Process.get(@met, []))

  defp infer_function(table, %{module: module} = map, function_arity) do
    find_def = fn function_arity -> definition(module, function_arity) end

    find_sig = fn function_arity -> lookup(table, {module, :sig, function_arity}, nil) end

    result =
      CompilerSupport.unobserved(fn ->
        Inference.infer_function(map, find_def, find_sig, table, function_arity)
      end)

    with {:ok, signature, local_sigs} <- result do
      {%{function_arity => signature}, local_sigs}
    end
  end

  # Functions that call each other need the order of the module inference.
  # It ends at the function when no other module read a signature of this
  # module on the way.
  defp infer_module(table, %{module: module} = map, function_arity) do
    find_def = fn function_arity -> definition(module, function_arity) end
    find_sig = fn function_arity -> lookup(table, {module, :sig, function_arity}, nil) end
    halt? = fn -> not Enum.any?(Process.get(@met), &match?({^module, _}, &1)) end

    {public, private} =
      map.kinds |> Enum.sort() |> Enum.split_with(fn {_, kind} -> kind in [:def, :defmacro] end)

    roots = for {function_arity, _kind} <- public ++ Enum.reverse(private), do: function_arity

    {signatures, local_sigs} =
      CompilerSupport.unobserved(fn ->
        Inference.infer_until(map, roots, find_def, find_sig, table, function_arity, halt?)
      end)

    pending =
      for [function_arity] <- :ets.match(table, {{module, :"$1"}, :_, :pending}),
          is_map_key(local_sigs, function_arity),
          into: %{function_arity => Map.get(signatures, function_arity, :none)},
          do: {function_arity, Map.get(signatures, function_arity, :none)}

    {pending, local_sigs}
  end

  defp lookup(table, key, default) do
    case :ets.lookup(table, key) do
      [{_key, value}] -> value
      [] -> default
    end
  end

  defp cache_chunk(table, module, contents) do
    Enum.each(contents.exports, fn {function_arity, info} ->
      signature =
        case info do
          %{sig: {key, _, _} = signature} when key in [:infer, :strong] -> signature
          _ -> :none
        end

      :ets.insert(table, {{module, function_arity}, Map.get(info, :deprecated), signature})
    end)

    Map.get(contents, :mode, :elixir)
  end

  # One insert, so another process reads the rows of a module in their final form
  defp cache_info(table, module, mode, exports, deprecated, pending) do
    pending = MapSet.new(pending)

    rows =
      for function_arity <- exports do
        signature = if function_arity in pending, do: :pending, else: :none
        {{module, function_arity}, Map.get(deprecated, function_arity), signature}
      end

    :ets.insert(table, [{module, mode} | rows])
  end

  defp info_exports(module) do
    try do
      module.__info__(:functions)
    rescue
      _ -> {:erlang, module.module_info(:exports)}
    else
      functions ->
        {elixir_mode(module.module_info(:attributes)), behaviour_exports(module) ++ functions}
    end
  end

  defp info_deprecated(module) do
    Map.new(module.__info__(:deprecated))
  rescue
    _ -> %{}
  end

  defp elixir_mode(attributes) do
    if Keyword.has_key?(attributes, :__protocol__), do: :protocol, else: :elixir
  end

  defp behaviour_exports(module) do
    if function_exported?(module, :behaviour_info, 1), do: [{:behaviour_info, 1}], else: []
  end
end
