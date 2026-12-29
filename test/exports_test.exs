defmodule ElixirTypes.ExportsTest do
  use ExUnit.Case, async: true

  alias ElixirTypes.{Cache, Exports}

  setup do
    cache = Cache.new()
    on_exit(fn -> if :ets.info(cache.table) != :undefined, do: Cache.delete(cache) end)
    %{cache: cache, table: cache.signatures}
  end

  test "returns signatures for Elixir modules", %{table: table} do
    assert {:ok, :elixir, nil, {:infer, _domain, [_ | _]}} =
             Exports.fetch_export(table, Enum, :count, 1, true)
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

    assert {:ok, :elixir, nil, _signature} =
             Exports.fetch_export(table, URI, :parse, 1, true)
  end

  test "follows the fetch_export contract for missing exports", %{table: table} do
    assert {:badfunction, :elixir} = Exports.fetch_export(table, Enum, :missing, 0, true)
    assert :badmodule = Exports.fetch_export(table, ElixirTypes.Missing, :run, 0, true)
  end
end
