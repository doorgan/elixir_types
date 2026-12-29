# SPDX-License-Identifier: Apache-2.0
# SPDX-FileCopyrightText: 2021 The Elixir Team
# SPDX-FileCopyrightText: 2012 Plataformatec
#
# Parts are derived from Module.ParallelChecker of Elixir v1.20.0.

defmodule ElixirTypes.Resolver.Code do
  @moduledoc """
  Resolves exports from the modules on the code path.

  Signatures come from the `ExCk` chunk when its checker version matches the
  vendored snapshot. A module compiled by another Elixir version has no such
  chunk, and its signatures are inferred from its debug info. Erlang modules
  resolve to their exports without a signature.

  The state is an ETS table owned by the caller. Call `forget/2` for a
  module that was compiled again, and `delete/1` when the table is no longer
  needed.
  """

  @behaviour ElixirTypes.Resolver

  alias ElixirTypes.CompilerSnapshot
  alias ElixirTypes.Inference
  alias ElixirTypes.Vendored.Elixir1_20.CompilerSupport

  @spec new() :: ElixirTypes.Resolver.t()
  def new do
    {__MODULE__, :ets.new(__MODULE__, [:set, :public, read_concurrency: true])}
  end

  @spec delete(ElixirTypes.Resolver.t()) :: true
  def delete({__MODULE__, table}), do: :ets.delete(table)

  @doc """
  Forget what the resolver knows about `module`, for a module that was
  compiled again or removed.
  """
  @spec forget(ElixirTypes.Resolver.t(), module()) :: true
  def forget({__MODULE__, table}, module) do
    :ets.match_delete(table, {{module, :_}, :_, :_})
    :ets.delete(table, module)
  end

  @impl true
  def fetch_export(table, module, function, arity, _force?) do
    case :ets.lookup(table, module) do
      [] ->
        cache_module(table, module)
        fetch_export(table, module, function, arity, false)

      [{_module, :not_found}] ->
        :badmodule

      [{_module, mode}] ->
        case :ets.lookup(table, {module, {function, arity}}) do
          [{_key, reason, signature}] -> {:ok, mode, reason, signature}
          [] -> {:badfunction, mode}
        end
    end
  end

  @doc """
  Return the decoded `ExCk` chunk of `module` when it matches the snapshot.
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
          cache_info(table, module, exports, info_deprecated(module))
          :ets.insert(table, {module, mode})
          if mode != :erlang, do: cache_inferred(table, module)
        else
          cache_object_code(table, module)
        end
    end
  end

  defp cache_object_code(table, module) do
    with {^module, binary, _filename} <- :code.get_object_code(module),
         {:ok, {^module, [exports: exports]}} <- :beam_lib.chunks(binary, [:exports]) do
      cache_info(table, module, exports, %{})
      :ets.insert(table, {module, :erlang})

      if cache_inferred(table, module) == :ok,
        do: :ets.insert(table, {module, :elixir})
    else
      _ -> :ets.insert(table, {module, :not_found})
    end
  end

  # A module without a chunk of the snapshot's version was compiled by
  # another Elixir version. The module is in the table before the inference
  # runs, so a module that calls it back resolves to its exports.
  defp cache_inferred(table, module) do
    with {:ok, map, md5} <- Inference.debug_info(module, []) do
      {signatures, _local_sigs} =
        CompilerSupport.unobserved(fn ->
          Inference.infer_module(map, md5, resolver: {__MODULE__, table})
        end)

      Enum.each(signatures, fn {function_arity, signature} ->
        :ets.update_element(table, {module, function_arity}, {3, signature})
      end)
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

  defp cache_info(table, module, exports, deprecated) do
    Enum.each(exports, fn function_arity ->
      :ets.insert(table, {{module, function_arity}, Map.get(deprecated, function_arity), :none})
    end)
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
