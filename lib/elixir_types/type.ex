defmodule ElixirTypes.Type do
  @moduledoc """
  A type inferred by the Elixir type checker.

  `ElixirTypes.signature/4` and `ElixirTypes.type_at/4` return their types as
  these structs. A type prints in the syntax of the Elixir type system with
  `to_string/2`, `Kernel.to_string/1`, string interpolation and
  `Kernel.inspect/1`:

      iex> {:ok, found} = ElixirTypes.type_at(~s(item = %{id: 1, name: "a"}\\nitem\\n), 2, 1)
      iex> found.type
      #ElixirTypes.Type<%{id: integer(), name: binary()}>
      iex> "the type is \#{found.type}"
      "the type is %{id: integer(), name: binary()}"

  `maps/1` returns the keys of the maps and structs in a type, and
  `subtype?/2` and `compatible?/2` compare two types.

  The struct wraps a descriptor of the type checker. Use the functions of
  this module to read it, or `ElixirTypes.CompilerTypes` to work with the
  descriptor itself.
  """

  alias ElixirTypes.CompilerSnapshot

  @enforce_keys [:descr]
  defstruct [:descr]

  @type t :: %__MODULE__{descr: term()}

  @doc """
  Wraps a descriptor of the type checker in a type.

      iex> descr = ElixirTypes.CompilerTypes.descriptor()
      iex> ElixirTypes.Type.new(descr.list(descr.atom()))
      #ElixirTypes.Type<list(atom())>

  """
  @spec new(term()) :: t()
  def new(descr), do: %__MODULE__{descr: descr}

  @doc """
  Returns the descriptor of the type checker.

      iex> {:ok, found} = ElixirTypes.type_at("count = 1\\ncount\\n", 2, 1)
      iex> descr = ElixirTypes.CompilerTypes.descriptor()
      iex> ElixirTypes.Type.descr(found.type) == descr.integer()
      true

  """
  @spec descr(t()) :: term()
  def descr(%__MODULE__{descr: descr}), do: descr

  @doc """
  Converts the type to a quoted expression in the syntax of the Elixir type
  system.

      iex> {:ok, found} = ElixirTypes.type_at(~s(item = %{id: 1}\\nitem\\n), 2, 1)
      iex> found.type |> ElixirTypes.Type.to_quoted() |> Macro.to_string()
      "%{id: integer()}"

  ## Options

  * `:collapse_structs` - when `true`, the fields of a struct are left out
    if they have the type of the struct's definition. Defaults to `true`.
  """
  @spec to_quoted(t(), keyword()) :: Macro.t()
  def to_quoted(%__MODULE__{descr: descr}, opts \\ []) do
    CompilerSnapshot.descriptor_module().to_quoted(descr, opts)
  end

  @doc """
  Converts the type to a string in the syntax of the Elixir type system.

      iex> {:ok, signature} = ElixirTypes.signature(:erlang, :abs, 1)
      iex> [domain] = signature.domain
      iex> ElixirTypes.Type.to_string(domain)
      "float() or integer()"

  It accepts the options of `to_quoted/2`.
  """
  @spec to_string(t(), keyword()) :: String.t()
  def to_string(%__MODULE__{descr: descr}, opts \\ []) do
    CompilerSnapshot.descriptor_module().to_quoted_string(descr, opts)
  end

  @doc """
  Returns `true` if every value of `left` is a value of `right`.

      iex> {:ok, signature} = ElixirTypes.signature(:erlang, :abs, 1)
      iex> [number] = signature.domain
      iex> [{[integer], _result} | _clauses] = signature.clauses
      iex> {to_string(integer), to_string(number)}
      {"integer()", "float() or integer()"}
      iex> ElixirTypes.Type.subtype?(integer, number)
      true
      iex> ElixirTypes.Type.subtype?(number, integer)
      false

  """
  @spec subtype?(t(), t()) :: boolean()
  def subtype?(%__MODULE__{descr: left}, %__MODULE__{descr: right}) do
    CompilerSnapshot.descriptor_module().subtype?(left, right)
  end

  @doc """
  Returns `true` if a value of type `left` is accepted where `right` is
  expected.

  This is the check the type checker runs on the arguments of a call. A
  `dynamic()` type is accepted if some of its values are in `right`:

      iex> descr = ElixirTypes.CompilerTypes.descriptor()
      iex> dynamic = ElixirTypes.Type.new(descr.dynamic())
      iex> integer = ElixirTypes.Type.new(descr.integer())
      iex> ElixirTypes.Type.compatible?(dynamic, integer)
      true
      iex> ElixirTypes.Type.subtype?(dynamic, integer)
      false

  """
  @spec compatible?(t(), t()) :: boolean()
  def compatible?(%__MODULE__{descr: left}, %__MODULE__{descr: right}) do
    CompilerSnapshot.descriptor_module().compatible?(left, right)
  end

  @doc """
  Returns the maps and structs the type can be, with their atom keys.

  Each element is `{struct, keys}`, and `struct` is `nil` for a map. The keys
  of a struct are the fields of its definition.

      iex> source = \"""
      ...> value = if System.get_env("HOME"), do: %URI{path: "/"}, else: %{id: 1}
      ...> value
      ...> \"""
      iex> {:ok, found} = ElixirTypes.type_at(source, 2, 1)
      iex> ElixirTypes.Type.maps(found.type)
      [
        {URI, [:scheme, :authority, :userinfo, :host, :port, :path, :query, :fragment]},
        {nil, [:id]}
      ]

  A type with no map or struct gives an empty list:

      iex> {:ok, found} = ElixirTypes.type_at("count = 1\\ncount\\n", 2, 1)
      iex> ElixirTypes.Type.maps(found.type)
      []

  """
  @spec maps(t()) :: [{module() | nil, [atom()]}]
  def maps(%__MODULE__{} = type), do: type |> to_quoted() |> quoted_maps()

  defp quoted_maps({operator, _meta, [left, right]}) when operator in [:or, :and],
    do: quoted_maps(left) ++ quoted_maps(right)

  defp quoted_maps({:dynamic, _meta, [type]}), do: quoted_maps(type)

  defp quoted_maps({:%, _meta, [{:__aliases__, _, segments}, _map]}) do
    struct = Module.concat(segments)
    [{struct, for(%{field: field} <- struct.__info__(:struct) || [], do: field)}]
  end

  defp quoted_maps({:%{}, _meta, pairs}),
    do: [{nil, for({{:__block__, _, [key]}, _type} when is_atom(key) <- pairs, do: key)}]

  defp quoted_maps(_type), do: []

  @doc """
  Returns the type of the value that the atom `key` has in a map or struct.

      iex> source = "user = %{name: \\"Ada\\", age: 36}\\nuser\\n"
      iex> {:ok, found} = ElixirTypes.type_at(source, 2, 1)
      iex> {:ok, type} = ElixirTypes.Type.map_fetch(found.type, :age)
      iex> to_string(type)
      "integer()"

  A type that has no value for the key gives `:error`:

      iex> {:ok, found} = ElixirTypes.type_at("count = 1\\ncount\\n", 2, 1)
      iex> ElixirTypes.Type.map_fetch(found.type, :age)
      :error

  """
  @spec map_fetch(t(), atom()) :: {:ok, t()} | :error
  def map_fetch(%__MODULE__{descr: descr}, key) when is_atom(key) do
    case CompilerSnapshot.descriptor_module().map_fetch_key(descr, key) do
      {_optional?, value} -> {:ok, new(value)}
      _no_value -> :error
    end
  end

  @doc """
  Returns the atom keys of the keyword lists the type can be.

      iex> source = "options = [limit: 10, order: :asc]\\noptions\\n"
      iex> {:ok, found} = ElixirTypes.type_at(source, 2, 1)
      iex> ElixirTypes.Type.keyword_keys(found.type)
      [:limit, :order]

  A type with no keyword list gives an empty list:

      iex> {:ok, found} = ElixirTypes.type_at("count = 1\\ncount\\n", 2, 1)
      iex> ElixirTypes.Type.keyword_keys(found.type)
      []

  """
  @spec keyword_keys(t()) :: [atom()]
  def keyword_keys(%__MODULE__{} = type),
    do: type |> to_quoted() |> quoted_keywords() |> Enum.uniq()

  defp quoted_keywords({operator, _meta, [left, right]}) when operator in [:or, :and],
    do: quoted_keywords(left) ++ quoted_keywords(right)

  defp quoted_keywords({:dynamic, _meta, [type]}), do: quoted_keywords(type)

  defp quoted_keywords({list, _meta, [elements | _tail]}) when list in [:list, :non_empty_list],
    do: quoted_pairs(elements)

  defp quoted_keywords(_type), do: []

  defp quoted_pairs({:or, _meta, [left, right]}), do: quoted_pairs(left) ++ quoted_pairs(right)
  defp quoted_pairs({:{}, _meta, [{:__block__, _, [key]}, _value]}) when is_atom(key), do: [key]
  defp quoted_pairs(_type), do: []

  @doc """
  Returns the union of `types`.

  Use it for the type a function returns over all its clauses:

      iex> {:ok, signature} = ElixirTypes.signature(:erlang, :abs, 1)
      iex> results = for {_arguments, result} <- signature.clauses, do: result
      iex> results |> ElixirTypes.Type.union() |> to_string()
      "float() or integer()"

  """
  @spec union([t()]) :: t()
  def union(types) do
    descr = CompilerSnapshot.descriptor_module()
    new(Enum.reduce(types, descr.none(), &descr.opt_union(&1.descr, &2)))
  end

  @doc """
  Returns the atoms of a type.

  Use it to find the modules a value can be:

      iex> source = \"""
      ...> module = if System.get_env("HOME"), do: String, else: :lists
      ...> module
      ...> \"""
      iex> {:ok, found} = ElixirTypes.type_at(source, 2, 1)
      iex> ElixirTypes.Type.atoms(found.type)
      [String, :lists]

  A type with no atom gives an empty list:

      iex> {:ok, found} = ElixirTypes.type_at("count = 1\\ncount\\n", 2, 1)
      iex> ElixirTypes.Type.atoms(found.type)
      []

  """
  @spec atoms(t()) :: [atom()]
  def atoms(%__MODULE__{} = type), do: type |> to_quoted() |> quoted_atoms()

  defp quoted_atoms({:or, _meta, [left, right]}), do: quoted_atoms(left) ++ quoted_atoms(right)
  defp quoted_atoms({:dynamic, _meta, [type]}), do: quoted_atoms(type)
  defp quoted_atoms({:__aliases__, _meta, segments}), do: [Module.concat(segments)]
  defp quoted_atoms({:__block__, _meta, [atom]}) when is_atom(atom), do: [atom]
  defp quoted_atoms(_type), do: []

  defimpl Inspect do
    def inspect(type, _opts), do: "#ElixirTypes.Type<" <> ElixirTypes.Type.to_string(type) <> ">"
  end

  defimpl String.Chars do
    def to_string(type), do: ElixirTypes.Type.to_string(type)
  end
end
