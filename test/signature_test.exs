defmodule ElixirTypes.SignatureTest do
  use ExUnit.Case, async: true

  alias ElixirTypes.{Signature, Type}
  alias ElixirTypes.Vendored.CompilerSupport

  doctest ElixirTypes
  doctest ElixirTypes.Signature

  defp clauses(%Signature{clauses: clauses}) do
    for {arguments, return} <- clauses do
      {Enum.map(arguments, &Type.to_string/1), Type.to_string(return)}
    end
  end

  @tag :stored_signatures
  test "reads the signature from the ExCk chunk" do
    assert {:ok, %Signature{source: :chunk, kind: :infer} = signature} =
             ElixirTypes.signature(Enum, :count, 1)

    assert [
             {["list(term())"], "integer()"},
             {["not empty_list() and not non_empty_list(term(), term())"], "dynamic()"}
           ] = clauses(signature)
  end

  test "reads signatures the type core defines" do
    assert {:ok, %Signature{source: :builtin, kind: :strong} = signature} =
             ElixirTypes.signature(:erlang, :is_atom, 1)

    assert [{["atom()"], "true"}, {["not atom()"], "false"}] = clauses(signature)
  end

  @tag :stored_signatures
  test "infers from debug info the signatures the compiler stored" do
    {:ok, chunk} = ElixirTypes.Exports.checker_chunk(Enum)

    for {{function, arity}, %{sig: {_, _, _}}} <- chunk.exports do
      {:ok, stored} = ElixirTypes.signature(Enum, function, arity, sources: [:chunk])

      assert {:ok, %Signature{source: :debug_info} = inferred} =
               ElixirTypes.signature(Enum, function, arity, sources: [:debug_info])

      assert {inferred.domain, inferred.clauses} == {stored.domain, stored.clauses}
    end
  end

  test "infers from debug info a module that builds its own struct" do
    assert {:ok, %Signature{source: :debug_info}} =
             ElixirTypes.signature(URI, :parse, 1, sources: [:debug_info])
  end

  test "numbers the expressions of a clause that an older Elixir compiled" do
    wildcard = {:->, [], [[{:_, [], Kernel}], :ok]}
    body = {:case, [], [{:value, [version: 0], nil}, [do: [wildcard]]]}

    assert {[], [{:value, [version: 0], nil}], [], {:case, case_meta, [_value, [do: [clause]]]}} =
             CompilerSupport.upgrade_clause({[], [{:value, [version: 0], nil}], [], body})

    assert {:->, [], [[{:_, wildcard_meta, Kernel}], :ok]} = clause
    assert [case_meta[:version], wildcard_meta[:version]] == [1, 2]
  end

  test "returns an error when no source has a signature" do
    assert {:error, :module_not_found} = ElixirTypes.signature(ElixirTypes.Missing, :run, 0)
    assert {:error, :undefined_function} = ElixirTypes.signature(Enum, :missing, 0)
    assert {:error, :no_debug_info} = ElixirTypes.signature(:lists, :map, 2)
  end
end
