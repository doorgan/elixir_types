defmodule ElixirTypes.Type do
  @moduledoc """
  A type produced by the Elixir type checker.

  The struct wraps a descriptor of the vendored compiler snapshot. Treat the
  descriptor as opaque and use the functions in this module to inspect it.
  """

  alias ElixirTypes.CompilerSnapshot

  @enforce_keys [:descr]
  defstruct [:descr]

  @type t :: %__MODULE__{descr: term()}

  @doc false
  @spec new(term()) :: t()
  def new(descr), do: %__MODULE__{descr: descr}

  @doc """
  Return the compiler descriptor.
  """
  @spec descr(t()) :: term()
  def descr(%__MODULE__{descr: descr}), do: descr

  @doc """
  Convert the type to quoted Elixir type syntax.
  """
  @spec to_quoted(t(), keyword()) :: Macro.t()
  def to_quoted(%__MODULE__{descr: descr}, opts \\ []) do
    CompilerSnapshot.descriptor_module().to_quoted(descr, opts)
  end

  @doc """
  Convert the type to a string in Elixir type syntax.
  """
  @spec to_string(t(), keyword()) :: String.t()
  def to_string(%__MODULE__{descr: descr}, opts \\ []) do
    CompilerSnapshot.descriptor_module().to_quoted_string(descr, opts)
  end

  @doc """
  Return `true` when every value of `left` is a value of `right`.
  """
  @spec subtype?(t(), t()) :: boolean()
  def subtype?(%__MODULE__{descr: left}, %__MODULE__{descr: right}) do
    CompilerSnapshot.descriptor_module().subtype?(left, right)
  end

  @doc """
  Return `true` when `left` is compatible with `right` under gradual typing.
  """
  @spec compatible?(t(), t()) :: boolean()
  def compatible?(%__MODULE__{descr: left}, %__MODULE__{descr: right}) do
    CompilerSnapshot.descriptor_module().compatible?(left, right)
  end

  @doc """
  Return the maps and structs the type can be, with their atom keys.

  Each element is `{struct, keys}`, and `struct` is `nil` for a map. The keys
  of a struct are the fields of its definition.

      iex> {:ok, found} = ElixirTypes.type_at(source, line, column)
      iex> ElixirTypes.Type.to_string(found.type)
      "%URI{} or %{id: integer()} or nil"
      iex> ElixirTypes.Type.maps(found.type)
      [{URI, [:scheme, :authority, :userinfo, :host, :port, :path, :query, :fragment]}, {nil, [:id]}]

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
