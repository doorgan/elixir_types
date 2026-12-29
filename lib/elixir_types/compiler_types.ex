defmodule ElixirTypes.CompilerTypes do
  @moduledoc """
  The data structures of the vendored Elixir type checker.

  The type checker represents a type as a descriptor. `descriptor/0` returns
  the module that builds and compares descriptors, and `infer_expr/3` returns
  the descriptor of an expression. Wrap a descriptor with
  `ElixirTypes.Type.new/1` to print it:

      iex> descr = ElixirTypes.CompilerTypes.descriptor()
      iex> ElixirTypes.Type.new(descr.opt_union(descr.integer(), descr.atom([:ok])))
      #ElixirTypes.Type<:ok or integer()>

  The descriptor module and the descriptors are the ones of the Elixir
  revision listed in the `NOTICE` file, and they change when a release of
  this package moves to a newer revision.
  """

  alias ElixirTypes.CompilerSnapshot

  @type descriptor :: term()

  @doc """
  Returns the descriptor of a quoted expression and the context of the type
  checker after the expression.

  With a `Macro.Env`, the expression is expanded in that environment first:

      iex> {descriptor, _context} =
      ...>   ElixirTypes.CompilerTypes.infer_expr(quote(do: 1 + 2), __ENV__)
      iex> ElixirTypes.Type.new(descriptor)
      #ElixirTypes.Type<integer()>

  The other forms take an expression that is already expanded, which has
  remote calls in place of operators and imports:

      iex> expression = {{:., [], [:erlang, :+]}, [], [1, 2.0]}
      iex> {descriptor, _context} = ElixirTypes.CompilerTypes.infer_expr(expression)
      iex> ElixirTypes.Type.new(descriptor)
      #ElixirTypes.Type<float()>

  ## Options

  * `:file` - the file name the type checker reports. Defaults to the file
    of the environment, or to `"nofile"`.
  * `:module` - the module the expression belongs to. Defaults to the module
    of the environment.
  """
  @spec infer_expr(Macro.t(), Macro.Env.t() | keyword() | nil, keyword()) ::
          {descriptor(), map()}
  def infer_expr(ast, env_or_options \\ nil, options \\ []) do
    CompilerSnapshot.infer_expr(ast, env_or_options, options)
  end

  @doc """
  Returns the module that builds and compares descriptors.

  It is the descriptor module of the Elixir type checker, with functions for the
  basic types, unions, intersections, differences, maps, tuples, lists and
  functions:

      iex> descr = ElixirTypes.CompilerTypes.descriptor()
      iex> descr.subtype?(descr.integer(), descr.term())
      true
      iex> ElixirTypes.Type.new(descr.closed_map(id: {descr.integer(), false}))
      #ElixirTypes.Type<%{id: integer()}>

  """
  @spec descriptor() :: module()
  def descriptor, do: CompilerSnapshot.descriptor_module()
end
