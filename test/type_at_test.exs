defmodule ElixirTypes.TypeAtTest do
  use ExUnit.Case, async: true

  alias ElixirTypes.{Cache, Type, TypeAt}

  doctest ElixirTypes.Cache
  doctest ElixirTypes.TypeAt

  @file_name "test/support/fixtures.ex"
  @source File.read!(@file_name)

  # Queries the nth whole-word occurrence of `name` on the first line that
  # contains `line_text`.
  defp at(line_text, name, options \\ []) do
    {source, options} = Keyword.pop(options, :source, @source)
    {nth, options} = Keyword.pop(options, :nth, 0)
    lines = String.split(source, "\n")
    index = Enum.find_index(lines, &String.contains?(&1, line_text))

    [{column, _length}] =
      ~r/(?<![\w:@])#{Regex.escape(name)}(?![\w?!])/
      |> Regex.scan(Enum.at(lines, index), return: :index)
      |> Enum.at(nth)

    ElixirTypes.type_at(source, index + 1, column + 1, [file: @file_name] ++ options)
  end

  defp type(result) do
    assert {:ok, %TypeAt{type: type}} = result
    type
  end

  defp type!(result), do: result |> type() |> Type.to_string()

  describe "unchanged source" do
    test "returns the type of a variable bound in a clause head" do
      assert {:ok, %TypeAt{kind: :variable, name: :value, line: 4, column: 16, source: :source}} =
               at("def classify", "value")
    end

    test "returns variable types from the scopes the clause leaves" do
      assert type!(at("count when is_integer", "count")) == "integer()"
      assert type!(at("doubled = count", "doubled")) == "integer()"
      assert type!(at("Enum.map(fn item", "item")) == "dynamic(float() or integer())"
    end

    test "returns the type the checker refines through previous clauses" do
      assert type!(at("_other ->", "_other")) == "dynamic(not binary() and not integer())"
    end

    test "returns the type of remote and local calls" do
      assert {:ok, %TypeAt{kind: :call, name: {:erlang, :length, 1}} = length} =
               at("|> length()", "length")

      assert Type.to_string(length.type) == "integer()"

      assert {:ok, %TypeAt{name: {ElixirTypes.Fixtures.Cursor, :sum, 2}}} =
               at("def total", "sum")
    end

    test "expands with the aliases and imports of use and nested modules" do
      assert {:ok, %TypeAt{name: {ElixirTypes.Fixtures.Struct, :new, 1}, source: :source}} =
               at("def make, do: Struct", "new")

      assert {:ok, %TypeAt{name: {ElixirTypes.Fixtures.Outer.Inner, :make, 0}}} =
               at("def call_inner", "make")

      assert {:ok, %TypeAt{name: {ElixirTypes.Fixtures.Helpers, :shout, 1}}} =
               at("def loud", "shout")
    end

    test "expands the module's own struct and literal attributes" do
      assert {:ok, %TypeAt{source: :source} = result} = at("def bump(", "count", nth: 1)
      assert Type.to_string(result.type) == "dynamic(float() or integer())"
    end

    test "expands implementations" do
      assert type!(at("def to_string(%{name: name})", "name", nth: 1)) == "binary()"
    end
  end

  describe "edited source" do
    test "checks the edited definition" do
      edited = String.replace(@source, "doubled = count * 2", "doubled = count * 2.5")
      assert type!(at("doubled = count", "doubled", source: edited)) == "float()"
    end

    test "checks definitions of modules that were never compiled" do
      source = """
      defmodule ElixirTypes.Scratch do
        alias ElixirTypes.Fixtures.Struct

        @greeting "hello"

        def run(name) do
          text = @greeting <> name
          {Struct.new(name), text}
        end
      end
      """

      assert type!(at("text = @greeting", "text", source: source)) == "binary()"

      assert {:ok, %TypeAt{name: {ElixirTypes.Fixtures.Struct, :new, 1}}} =
               at("{Struct.new", "new", source: source)
    end
  end

  describe "compiled definitions" do
    @describetag :compiled_columns

    test "stand for a definition the source cannot expand at the same position" do
      assert {:ok, %TypeAt{source: :beam} = result} = at("def matches?", "text")
      assert Type.to_string(result.type) == "binary()"

      moved = String.replace(@source, "  def matches?(text)", "\n  def matches?(text)")
      assert {:error, {:expand, _message}} = at("def matches?", "text", source: moved)
    end

    test "answer for definitions that module body code generates" do
      assert {:ok, %TypeAt{kind: :variable, name: :arg, source: :beam}} =
               at("def unquote(name)(arg)", "arg")

      line = Enum.find_index(String.split(@source, "\n"), &(&1 =~ "def unquote(name)(arg)")) + 1

      assert {:ok, [%TypeAt{name: :arg, source: :beam}, %TypeAt{name: :arg, source: :beam}]} =
               ElixirTypes.variables_at(@source, line, file: @file_name)
    end
  end

  describe "code outside a definition" do
    test "is checked as a function body in a script" do
      source = """
      map = Map.put(%{id: 1}, :name, 2)
      map
      """

      assert {:ok, %TypeAt{kind: :variable, name: :map} = result} =
               ElixirTypes.type_at(source, 2, 1)

      assert Type.to_string(result.type) == "%{id: integer(), name: integer()}"
    end

    test "returns the variables at the positions where they are written" do
      source = """
      map = Map.put(%{id: 1}, :name, 2)
      map
      """

      assert {:ok, %TypeAt{name: :map, line: 1, column: 1} = first} =
               ElixirTypes.type_at(source, 1, 1)

      assert Type.to_string(first.type) == "%{id: integer(), name: integer()}"

      assert {:ok, [^first, %TypeAt{name: :map, line: 2, column: 1, type: type}]} =
               ElixirTypes.variables_at(source, 2)

      assert type == first.type
    end

    test "is checked in the block of a macro call that defines a function" do
      source = """
      defmodule ElixirTypes.Fixtures.BlockTest do
        use ExUnit.Case

        describe "parse" do
          test "returns a struct", %{url: url} do
            uri = URI.parse(url)
            assert uri
          end
        end
      end
      """

      assert Type.maps(type(ElixirTypes.type_at(source, 7, 14))) == [
               {URI, [:scheme, :authority, :userinfo, :host, :port, :path, :query, :fragment]}
             ]
    end

    test "is checked with the earlier expressions of a module body" do
      source = """
      defmodule ElixirTypes.Fixtures.Body do
        @moduledoc false
        limits = %{items: 1}
        IO.inspect(limits)
        def limits, do: unquote(Macro.escape(limits))
      end
      """

      assert type!(ElixirTypes.type_at(source, 4, 14)) == "%{items: integer()}"
    end
  end

  test "returns errors for positions without a typed symbol" do
    assert {:error, :not_found} = ElixirTypes.type_at(@source, 1, 1)
    assert {:error, :no_types} = at("defmacro twice", "expr", nth: 1)
    assert {:error, :syntax_error} = ElixirTypes.type_at("defmodule X do def f( end", 1, 20)
  end

  test "returns every variable of a clause with the type of its position" do
    for line_text <- ["doubled = count", "def pipeline", "def name(%URI", "%{struct | count"] do
      line = Enum.find_index(String.split(@source, "\n"), &String.contains?(&1, line_text)) + 1

      assert {:ok, [_ | _] = variables} =
               ElixirTypes.variables_at(@source, line, file: @file_name)

      for variable <- variables do
        assert {:ok, variable} ==
                 ElixirTypes.type_at(@source, variable.line, variable.column, file: @file_name)
      end
    end

    macro = Enum.find_index(String.split(@source, "\n"), &String.contains?(&1, "defmacro twice"))
    assert {:error, :no_types} = ElixirTypes.variables_at(@source, macro + 1, file: @file_name)
    assert {:error, :not_found} = ElixirTypes.variables_at(@source, 1, file: @file_name)
  end

  test "keeps the module data in a cache until the module is forgotten" do
    %Cache{table: table} = cache = Cache.new()
    module = ElixirTypes.Fixtures.Cursor

    first = at("doubled = count", "doubled", cache: cache)
    assert [_ | _] = :ets.lookup(table, {:compiled, module})
    assert at("doubled = count", "doubled", cache: cache) == first

    Cache.forget(cache, module)

    assert [] = :ets.lookup(table, {:compiled, module})
    assert [] = :ets.match(table, {{:definition, module, :_}, :_})

    Cache.delete(cache)
  end
end
