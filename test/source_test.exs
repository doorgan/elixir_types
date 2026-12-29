defmodule ElixirTypes.SourceTest do
  use ExUnit.Case, async: true

  alias ElixirTypes.{Inference, Source}

  @file_name "test/support/fixtures.ex"

  # Parser options other than columns add metadata the compiler keeps only
  # in debug info, so the comparison keeps line, column and version.
  defp normalize({meta, args, guards, body}) when is_list(meta) and is_list(args),
    do: {keep(meta), normalize(args), normalize(guards), normalize(body)}

  defp normalize({left, meta, right}) when is_list(meta),
    do: {normalize(left), keep(meta), normalize(right)}

  defp normalize(node) when is_tuple(node),
    do: node |> Tuple.to_list() |> normalize() |> List.to_tuple()

  defp normalize(node) when is_list(node), do: Enum.map(node, &normalize/1)
  defp normalize(node), do: node

  defp keep(meta) do
    if Keyword.keyword?(meta), do: Keyword.take(meta, [:line, :column, :version]), else: meta
  end

  @tag :compiled_columns
  test "expands each definition to the clauses the compiler stores" do
    {:ok, ast} = Source.parse(File.read!(@file_name), @file_name, [])

    lines =
      for {kind, meta, [_head, _body]} <- ast |> Macro.prewalker() |> Enum.to_list(),
          kind in [:def, :defp],
          do: meta[:line]

    checked =
      for line <- lines,
          {:ok, location} <- [Source.locate(ast, line, @file_name)],
          {:ok, clauses} <- [Source.expand(location)] do
        {:ok, map, _md5} = Inference.debug_info(location.module, [])
        {_, _, _, compiled} = List.keyfind(map.definitions, location.fun_arity, 0)

        assert normalize(Enum.at(clauses, location.index)) ==
                 normalize(Enum.at(compiled, location.index))
      end

    # Every definition but the regex attribute read and the generated ones
    assert length(checked) == length(lines) - 2
  end
end
