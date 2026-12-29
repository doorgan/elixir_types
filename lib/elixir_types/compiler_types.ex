defmodule ElixirTypes.CompilerTypes do
  @moduledoc """
  The low-level API of the vendored Elixir type checker.

  The low-level API returns Elixir compiler descriptors. Wrap a descriptor in
  `ElixirTypes.Type` to print or compare it.
  """

  alias ElixirTypes.CompilerSnapshot

  @type descriptor :: term()

  @doc """
  Return the vendored compiler version.
  """
  @spec snapshot() :: atom()
  def snapshot, do: CompilerSnapshot.snapshot()

  @doc """
  Infer all local definitions in compiler definition format.

  This is `Module.Types.infer/7` of the vendored checker.
  """
  def infer(module, file, attrs, defs, used_private, env, cache) do
    CompilerSnapshot.infer(module, file, attrs, defs, used_private, env, cache)
  end

  @doc """
  Run the warning pass of the vendored checker.
  """
  def warnings(module, file, attrs, defs, no_warn_undefined, cache) do
    CompilerSnapshot.warnings(module, file, attrs, defs, no_warn_undefined, cache)
  end

  @doc """
  Infer one compiler expression with the vendored compiler expression pass.

  Pass a `%Macro.Env{}` to use its module, file, and warning context.
  """
  def infer_expr(ast, env_or_options \\ nil, options \\ []) do
    CompilerSnapshot.infer_expr(ast, env_or_options, options)
  end

  @doc """
  Return the vendored set-theoretic descriptor module.

  The descriptor API includes unions, intersections, differences, gradual
  types, recursive types, function domains, maps, tuples, lists, and printers.
  """
  def descriptor, do: CompilerSnapshot.descriptor_module()

  @doc """
  Return the vendored expression inference module.
  """
  def expression, do: CompilerSnapshot.expression_module()

  @doc """
  Return the vendored pattern inference module.
  """
  def pattern, do: CompilerSnapshot.pattern_module()
end
