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

  defimpl Inspect do
    def inspect(type, _opts), do: "#ElixirTypes.Type<" <> ElixirTypes.Type.to_string(type) <> ">"
  end

  defimpl String.Chars do
    def to_string(type), do: ElixirTypes.Type.to_string(type)
  end
end
