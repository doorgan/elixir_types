defmodule ElixirTypes.ExportsTest do
  use ExUnit.Case, async: true

  alias ElixirTypes.{Cache, Exports, Fixtures, Inference}

  setup do
    cache = Cache.new()
    on_exit(fn -> if :ets.info(cache.table) != :undefined, do: Cache.delete(cache) end)
    %{cache: cache, table: cache.signatures}
  end

  test "returns signatures for Elixir modules", %{table: table} do
    assert {:ok, :elixir, nil, {:infer, _domain, [_ | _]}} =
             Exports.fetch_export(table, Enum, :count, 1, true)
  end

  for module <- [Fixtures.Cursor, Fixtures.Struct, Fixtures.Outer, Fixtures.Cycle] do
    test "returns the signatures of the module inference for #{inspect(module)}", %{table: table} do
      module = unquote(module)
      {:ok, map, md5} = Inference.debug_info(module, [])
      {signatures, _local_sigs} = Inference.infer_module(map, md5, [])

      assert map_size(signatures) > 0

      for {{function, arity}, signature} <- signatures do
        assert {:ok, :elixir, nil, ^signature} =
                 Exports.fetch_export(table, module, function, arity, true)
      end
    end
  end

  test "returns the same signature to processes that share a cache", %{table: table} do
    {:ok, map, md5} = Inference.debug_info(Fixtures.Cycle, [])
    {%{{:parity, 1} => signature}, _local_sigs} = Inference.infer_module(map, md5, [])

    results =
      1..8
      |> Task.async_stream(fn _ ->
        Exports.fetch_export(table, Fixtures.Cycle, :parity, 1, true)
      end)
      |> Enum.map(fn {:ok, result} -> result end)

    assert results == List.duplicate({:ok, :elixir, nil, signature}, 8)
  end

  test "warm infers the signatures of the public functions", %{table: table} do
    {:ok, map, md5} = Inference.debug_info(Fixtures.Cycle, [])
    {signatures, _local_sigs} = Inference.infer_module(map, md5, [])

    assert :ok = Exports.warm(table, [Fixtures.Cycle, :lists, ElixirTypes.Missing])

    for {function_arity, signature} <- signatures do
      assert [{_key, nil, ^signature}] = :ets.lookup(table, {Fixtures.Cycle, function_arity})
    end
  end

  test "the cache source returns the signatures that the cache holds", %{cache: cache} do
    options = [cache: cache, sources: [:cache]]
    assert {:error, :not_inferred} = ElixirTypes.signature(Fixtures.Cycle, :parity, 1, options)

    {:ok, inferred} = ElixirTypes.signature(Fixtures.Cycle, :parity, 1, sources: [:debug_info])
    assert :ok = ElixirTypes.Cache.warm(cache, [Fixtures.Cycle, :lists, ElixirTypes.Missing])

    assert {:ok, %{source: :cache} = held} =
             ElixirTypes.signature(Fixtures.Cycle, :parity, 1, options)

    assert held.clauses == inferred.clauses

    assert {:error, :undefined_function} =
             ElixirTypes.signature(Fixtures.Cycle, :none, 0, options)

    assert {:error, :no_signature} = ElixirTypes.signature(:lists, :map, 2, options)

    assert {:error, :module_not_found} =
             ElixirTypes.signature(ElixirTypes.Missing, :run, 0, options)
  end

  test "returns exports without signatures for Erlang modules", %{table: table} do
    assert {:ok, :erlang, nil, :none} = Exports.fetch_export(table, :lists, :map, 2, true)
  end

  test "resolves a forgotten module again", %{cache: cache, table: table} do
    assert {:ok, :elixir, nil, _signature} =
             Exports.fetch_export(table, URI, :parse, 1, true)

    assert [_ | _] = :ets.lookup(table, URI)

    Cache.forget(cache, URI)

    assert [] = :ets.lookup(table, URI)
    assert [] = :ets.match(table, {{URI, :_, :_}, :_})

    assert {:ok, :elixir, nil, _signature} =
             Exports.fetch_export(table, URI, :parse, 1, true)
  end

  test "follows the fetch_export contract for missing exports", %{table: table} do
    assert {:badfunction, :elixir} = Exports.fetch_export(table, Enum, :missing, 0, true)
    assert :badmodule = Exports.fetch_export(table, ElixirTypes.Missing, :run, 0, true)
  end
end
