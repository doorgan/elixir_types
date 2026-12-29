defmodule ElixirTypes.TypeTest do
  use ExUnit.Case, async: true

  alias ElixirTypes.{CompilerTypes, Type}

  doctest ElixirTypes.Type

  test "prints and compares checker descriptors" do
    descr = CompilerTypes.descriptor()
    integer = Type.new(descr.integer())
    number = Type.new(descr.opt_union(descr.integer(), descr.float()))

    assert Type.to_string(integer) == "integer()"
    assert "#{number}" == "float() or integer()"
    assert inspect(integer) == "#ElixirTypes.Type<integer()>"
    assert Type.subtype?(integer, number)
    refute Type.subtype?(number, integer)
    assert Type.compatible?(integer, number)
  end

  test "prints function types" do
    descr = CompilerTypes.descriptor()

    assert Type.to_string(Type.new(descr.fun([], descr.integer()))) == "(-> integer())"

    assert Type.to_string(Type.new(descr.fun([descr.integer()], descr.atom()))) ==
             "(integer() -> atom())"
  end

  test "lists the maps and structs of a type with their atom keys" do
    descr = CompilerTypes.descriptor()
    map = descr.closed_map(id: {descr.integer(), false})
    {:ok, parse} = ElixirTypes.signature(URI, :parse, 1)
    {_arguments, uri} = List.last(parse.clauses)

    assert Type.maps(Type.new(descr.opt_union(map, descr.atom([nil])))) == [{nil, [:id]}]
    assert Type.maps(Type.new(descr.dynamic(map))) == [{nil, [:id]}]
    assert Type.maps(Type.new(descr.integer())) == []

    assert [{URI, [:scheme, :authority, :userinfo, :host, :port, :path, :query, :fragment]}] =
             Type.maps(uri)
  end
end
