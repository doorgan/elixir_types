defmodule ElixirTypes.SourceTest do
  use ExUnit.Case, async: true

  alias ElixirTypes.{Inference, Source}

  @file_name "test/support/fixtures.ex"

  # Parser options other than columns add metadata the compiler keeps only
  # in debug info, so the comparison keeps line, column and version. It leaves
  # out the version of a match: a newer compiler numbers the matches of
  # expressions, and the upgrade of an older clause numbers every match.
  defp normalize({meta, args, guards, body}) when is_list(meta) and is_list(args),
    do: {keep(meta), renumber([normalize(args), normalize(guards), normalize(body)])}

  defp normalize({:=, meta, right}) when is_list(meta),
    do: {:=, Keyword.take(meta, [:line, :column]), normalize(right)}

  defp normalize({left, meta, right}) when is_list(meta),
    do: {normalize(left), keep(meta), normalize(right)}

  defp normalize(node) when is_tuple(node),
    do: node |> Tuple.to_list() |> normalize() |> List.to_tuple()

  defp normalize(node) when is_list(node), do: Enum.map(node, &normalize/1)
  defp normalize(node), do: node

  defp keep(meta) do
    if Keyword.keyword?(meta), do: Keyword.take(meta, [:line, :column, :version]), else: meta
  end

  # Each Elixir version numbers the variables of a clause in its own order,
  # so the comparison numbers them in the order they appear.
  defp renumber(clause) do
    {clause, _versions} =
      Macro.prewalk(clause, %{}, fn
        {name, meta, args}, versions when is_list(meta) ->
          case Keyword.fetch(meta, :version) do
            {:ok, version} ->
              versions = Map.put_new(versions, version, map_size(versions))
              {{name, Keyword.replace!(meta, :version, versions[version]), args}, versions}

            :error ->
              {{name, meta, args}, versions}
          end

        node, versions ->
          {node, versions}
      end)

    clause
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

  test "the vendored expander calls no module of the running compiler" do
    {:ok, modules} = :application.get_key(:elixir_types, :modules)

    calls =
      for module <- modules,
          match?("elixir_types_" <> _, Atom.to_string(module)),
          {^module, binary, _path} = :code.get_object_code(module),
          {:ok, {^module, [imports: imports]}} = :beam_lib.chunks(binary, [:imports]),
          {called, function, arity} <- imports,
          match?("elixir_" <> _, Atom.to_string(called)),
          not match?("elixir_types_" <> _, Atom.to_string(called)),
          do: {module, called, function, arity}

    assert calls == []
  end
end
