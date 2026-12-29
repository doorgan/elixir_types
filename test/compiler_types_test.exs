defmodule ElixirTypes.CompilerTypesTest do
  use ExUnit.Case, async: true

  alias ElixirTypes.CompilerTypes
  alias ElixirTypes.Vendored.Elixir1_20.Module.Types.Descr

  test "uses the pinned Elixir compiler snapshot" do
    assert :elixir_1_20 = CompilerTypes.snapshot()
  end

  test "runs the vendored expression checker" do
    ast = {{:., [], [:erlang, :+]}, [], [1, 2]}

    assert {actual, context} = CompilerTypes.infer_expr(ast)
    assert actual == Descr.integer()
    assert context.failed == false
    assert context.warnings == []
  end

  test "expands a quoted expression through the pinned compiler" do
    assert {actual, _context} = CompilerTypes.infer_expr(quote(do: 1 + 2), __ENV__)

    assert actual == Descr.integer()
  end
end
