defmodule ElixirTypes.CompilerSnapshot do
  @moduledoc """
  The vendored Elixir type checker that the package uses.

  The package vendors the Elixir v1.20 type checker under a private namespace.
  This module keeps the snapshot choice in one place and exposes the same data
  contracts that the compiler type checker uses.
  """

  alias ElixirTypes.Vendored.Elixir1_20.Module.Types

  @snapshot :elixir_1_20

  @spec snapshot() :: atom()
  def snapshot, do: @snapshot

  @doc """
  Return the `ExCk` chunk version that the snapshot reads and writes.
  """
  @spec checker_version() :: atom()
  def checker_version, do: :elixir_checker_v8

  @doc """
  Return the signature the type core defines for a remote function.

  These signatures cover functions such as `:erlang` BIFs that have no
  `ExCk` chunk. The result is `:none` when the core has no definition.
  """
  @spec builtin_signature(module(), atom(), arity()) :: term()
  def builtin_signature(module, function, arity) do
    ElixirTypes.Vendored.Elixir1_20.Module.Types.Apply.signature(module, function, arity)
  end

  @doc """
  Run the vendored module inference pass.

  `defs` uses the compiler definition format. The return value contains the
  inferred local signatures and unreachable definitions.
  """
  @spec infer(module(), term(), list(), list(), list(), Macro.Env.t(), {term(), term()}) ::
          {map(), list()}
  def infer(module, file, attrs, defs, used_private, env, cache) do
    Types.infer(module, file, attrs, defs, used_private, env, cache)
  end

  @doc """
  Run the module inference pass and keep every local signature.

  The return value contains the public signatures, as `infer/7` returns
  them, and the local signatures of all definitions.
  """
  @spec infer_module(module(), term(), list(), list(), Macro.Env.t(), {term(), term()}) ::
          {map(), map()}
  def infer_module(module, file, attrs, defs, env, cache) do
    Types.infer_module(module, file, attrs, defs, env, cache)
  end

  @doc """
  Check one clause of a definition and keep the context after its body.

  `local_sigs` are the local signatures from `infer_module/6`. The return
  value contains the stack, the context, and the variables of the scopes
  the clause leaves, keyed by version.
  """
  # credo:disable-for-next-line Credo.Check.Refactor.FunctionArity
  def infer_clause(module, file, attrs, defs, env, cache, fun_arity, index, local_sigs) do
    Types.infer_clause(module, file, attrs, defs, env, cache, fun_arity, index, local_sigs)
  end

  @doc """
  Run the vendored compiler warning pass.
  """
  @spec warnings(module(), term(), list(), list(), term(), term()) :: list()
  def warnings(module, file, attrs, defs, no_warn_undefined, cache) do
    Types.warnings(module, file, attrs, defs, no_warn_undefined, cache)
  end

  @doc """
  Infer one compiler expression with the vendored expression pass.

  The result contains the vendored descriptor and its updated compiler context.
  """
  def infer_expr(ast, env_or_options \\ nil, options \\ [])

  def infer_expr(ast, %Macro.Env{} = env, options) do
    {ast, env} = ElixirTypes.Vendored.Elixir1_20.CompilerSupport.expand(ast, env)

    infer_expr(
      ast,
      Keyword.merge([module: env.module, file: env.file, no_warn_undefined: env], options)
    )
  end

  def infer_expr(ast, nil, options) do
    infer_expr_with_options(ast, options)
  end

  def infer_expr(ast, options, []) when is_list(options) do
    infer_expr_with_options(ast, options)
  end

  defp infer_expr_with_options(ast, options) do
    mode = Keyword.get(options, :mode, :dynamic)
    file = Keyword.get(options, :file, "nofile")
    module = Keyword.get(options, :module)
    function = Keyword.get(options, :function, {:__query__, 0})
    no_warn_undefined = Keyword.get(options, :no_warn_undefined, :all)
    cache = Keyword.get(options, :cache)

    handler =
      Keyword.get(options, :local_handler, fn _meta, _fun_arity, _stack, _context -> false end)

    stack = Types.stack(mode, file, module, function, no_warn_undefined, cache, handler)
    context = Keyword.get(options, :context, Types.context())
    descriptor = descriptor_module()
    expression = expression_module()

    expression.of_expr(ast, descriptor.term(), ast, stack, context)
  end

  @doc """
  Return the descriptor module for the selected compiler snapshot.
  """
  def descriptor_module, do: ElixirTypes.Vendored.Elixir1_20.Module.Types.Descr

  @doc """
  Return the expression module for the selected compiler snapshot.
  """
  def expression_module, do: ElixirTypes.Vendored.Elixir1_20.Module.Types.Expr

  @doc """
  Return the pattern module for the selected compiler snapshot.
  """
  def pattern_module, do: ElixirTypes.Vendored.Elixir1_20.Module.Types.Pattern
end
