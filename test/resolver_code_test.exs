defmodule ElixirTypes.Resolver.CodeTest do
  use ExUnit.Case, async: true

  alias ElixirTypes.Resolver

  setup do
    {Resolver.Code, table} = resolver = Resolver.Code.new()
    on_exit(fn -> if :ets.info(table) != :undefined, do: Resolver.Code.delete(resolver) end)
    %{table: table}
  end

  test "returns signatures for Elixir modules", %{table: table} do
    assert {:ok, :elixir, nil, {:infer, _domain, [_ | _]}} =
             Resolver.Code.fetch_export(table, Enum, :count, 1, true)
  end

  test "returns exports without signatures for Erlang modules", %{table: table} do
    assert {:ok, :erlang, nil, :none} = Resolver.Code.fetch_export(table, :lists, :map, 2, true)
  end

  test "resolves a forgotten module again", %{table: table} do
    assert {:ok, :elixir, nil, _signature} =
             Resolver.Code.fetch_export(table, URI, :parse, 1, true)

    assert [_ | _] = :ets.lookup(table, URI)

    Resolver.Code.forget({Resolver.Code, table}, URI)

    assert [] = :ets.lookup(table, URI)

    assert {:ok, :elixir, nil, _signature} =
             Resolver.Code.fetch_export(table, URI, :parse, 1, true)
  end

  test "follows the fetch_export contract for missing exports", %{table: table} do
    assert {:badfunction, :elixir} = Resolver.Code.fetch_export(table, Enum, :missing, 0, true)
    assert :badmodule = Resolver.Code.fetch_export(table, ElixirTypes.Missing, :run, 0, true)
  end
end
