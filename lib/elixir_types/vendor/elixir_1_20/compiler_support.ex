# credo:disable-for-next-line Credo.Check.Readability.ModuleNames
defmodule ElixirTypes.Vendored.Elixir1_20.CompilerSupport do
  @moduledoc """
  The compiler services that the vendored type checker calls.

  The checker is the one of Elixir 1.20 on every Elixir version. This module
  has a version of each service for the Elixir releases that differ.
  """

  @query_key {__MODULE__, :query}

  @spec new_env(module(), String.t()) :: Macro.Env.t()
  def new_env(module, file) do
    %{:elixir_env.new() | module: module, file: file}
  end

  @doc """
  Expand one function clause the way the compiler expands a `def` clause.

  `env` is the environment of the definition, with `function` set. The
  clause is `{meta, args, guards, body}` as the compiler stores it, with
  defaults removed from `args`. Expansion runs macros but compiles nothing.
  """
  @spec expand_def_clause(tuple(), Macro.Env.t()) :: tuple()
  def expand_def_clause(clause, %Macro.Env{} = env) do
    clause |> :elixir_clauses.def(:elixir_env.env_to_ex(env), env) |> upgrade_clause()
  end

  @numbered [:case, :cond, :receive, :try, :for, :with, :fn]

  @doc """
  Give an expanded clause the form the Elixir 1.20 expander gives it.

  Since Elixir 1.20 the expander numbers the `case`, `cond`, `receive`,
  `try`, `for`, `with` and `fn` expressions and the `_` variables of a
  clause with the counter that numbers its variables. The checker reads
  these numbers. A module that an older Elixir compiled has clauses without
  them, also when a newer Elixir runs the checker.
  """
  @spec upgrade_clause(tuple()) :: tuple()
  def upgrade_clause({meta, args, guards, body}) do
    {_ast, last} =
      Macro.prewalk([args, guards, body], -1, fn
        {_, meta, _} = node, last when is_list(meta) ->
          {node, max(last, Keyword.get(meta, :version, -1))}

        node, last ->
          {node, last}
      end)

    {[args, guards, body], _next} =
      Macro.prewalk([args, guards, body], last + 1, fn
        {name, meta, args}, next
        when is_list(meta) and
               ((name in @numbered and is_list(args)) or (name == :_ and is_atom(args))) ->
          if Keyword.has_key?(meta, :version),
            do: {{name, meta, args}, next},
            else: {{name, [{:version, next} | meta], args}, next + 1}

        node, next ->
          {node, next}
      end)

    {meta, args, guards, body}
  end

  @spec infer_signatures?() :: boolean()
  def infer_signatures? do
    Process.get(@query_key) != nil or :elixir_config.get(:infer_signatures, true) != false
  end

  @spec expand(Macro.t(), Macro.Env.t()) :: {Macro.t(), Macro.Env.t()}
  def expand(ast, %Macro.Env{} = env) do
    {expanded, _state, expanded_env} = :elixir_expand.expand(ast, :elixir_env.env_to_ex(env), env)
    {expanded, expanded_env}
  end

  @spec calculate_span(keyword(), atom()) :: keyword()
  if Version.match?(System.version(), ">= 1.16.0") do
    def calculate_span(meta, name), do: :elixir_env.calculate_span(meta, name)
  else
    def calculate_span(meta, _name), do: meta
  end

  @spec prefix(atom()) :: String.t()
  if Version.match?(System.version(), ">= 1.16.0") do
    def prefix(prefix), do: :elixir_errors.prefix(prefix)
  else
    def prefix(prefix), do: "#{prefix}: "
  end

  @spec inline(module(), atom(), non_neg_integer()) :: {module(), atom()} | false
  def inline(module, function, arity), do: :elixir_rewrite.inline(module, function, arity)

  @spec erl_to_ex(module(), atom(), list()) :: term()
  if Version.match?(System.version(), ">= 1.18.0") do
    def erl_to_ex(module, function, args), do: :elixir_rewrite.erl_to_ex(module, function, args)
  else
    # The fourth element maps the arguments of the Elixir call to the Erlang ones
    def erl_to_ex(module, function, args) do
      {module, function, args} = :elixir_rewrite.erl_to_ex(module, function, args)
      {module, function, args, &Function.identity/1}
    end
  end

  @spec maybe_load_struct_info(keyword(), module(), atom(), Macro.Env.t() | term()) ::
          {:ok, list()} | {:error, term()}
  cond do
    Version.match?(System.version(), ">= 1.20.0") ->
      def maybe_load_struct_info(meta, module, mode, env),
        do: :elixir_map.maybe_load_struct_info(meta, module, mode, env)

    Version.match?(System.version(), ">= 1.18.0") ->
      def maybe_load_struct_info(meta, module, _mode, env),
        do: :elixir_map.maybe_load_struct_info(meta, module, [], false, env)

    true ->
      def maybe_load_struct_info(_meta, module, _mode, _env) do
        if Code.ensure_loaded?(module) and function_exported?(module, :__info__, 1) do
          {:ok, module.__info__(:struct)}
        else
          {:error, {:struct_undef, module}}
        end
      end
  end

  @spec fetch_export(term(), module(), atom(), non_neg_integer(), boolean()) :: term()
  def fetch_export({ElixirTypes.Resolver, resolver, state}, module, function, arity, force?) do
    resolver.fetch_export(state, module, function, arity, force?)
  end

  @spec popcount(non_neg_integer()) :: non_neg_integer()
  if Version.match?(System.version(), ">= 1.20.0") do
    def popcount(integer), do: Integer.popcount(integer)
  else
    def popcount(0), do: 0
    def popcount(integer), do: Bitwise.band(integer, 1) + popcount(Bitwise.bsr(integer, 1))
  end

  @spec sum_by(Enumerable.t(), (term() -> number())) :: number()
  if Version.match?(System.version(), ">= 1.18.0") do
    def sum_by(enumerable, fun), do: Enum.sum_by(enumerable, fun)
  else
    def sum_by(enumerable, fun), do: Enum.reduce(enumerable, 0, &(fun.(&1) + &2))
  end

  @spec color(Inspect.Algebra.t(), IO.ANSI.ansidata()) :: Inspect.Algebra.t()
  @spec fold([Inspect.Algebra.t()], (Inspect.Algebra.t(), Inspect.Algebra.t() ->
                                       Inspect.Algebra.t())) :: Inspect.Algebra.t()
  @spec hint_for_missing_module(module(), atom(), arity()) :: String.t()
  @spec hint_for_loaded_module(module(), atom(), arity()) :: String.t()
  if Version.match?(System.version(), ">= 1.18.0") do
    def color(doc, color), do: Inspect.Algebra.color(doc, color)
    def fold(docs, fun), do: Inspect.Algebra.fold(docs, fun)

    def hint_for_missing_module(module, function, arity),
      do: UndefinedFunctionError.hint_for_missing_module(module, function, arity)

    def hint_for_loaded_module(module, function, arity),
      do: UndefinedFunctionError.hint_for_loaded_module(module, function, arity)
  else
    def color(doc, _color), do: doc
    def fold(docs, fun), do: Inspect.Algebra.fold_doc(docs, fun)
    def hint_for_missing_module(_module, _function, _arity), do: ""
    def hint_for_loaded_module(_module, _function, _arity), do: ""
  end

  @doc """
  Run `fun` as a type query outside a compilation.

  The compiler options of the current VM describe its own compilations, so a
  query always infers signatures. The compiler reports errors and warnings
  through `:elixir_errors`, which prints them or fails the compilation. A
  query collects them and returns them with the result.
  """
  @spec query((-> result)) :: {result, [{:error | :warning, term()}]}
        when result: term()
  def query(fun) do
    previous = Process.put(@query_key, [])

    try do
      result = fun.()
      {result, Enum.reverse(Process.get(@query_key))}
    after
      if previous,
        do: Process.put(@query_key, previous),
        else: Process.delete(@query_key)
    end
  end

  @observed_key {__MODULE__, :observed}

  @doc """
  Run `fun` and return the variables of every scope the checker leaves.

  The checker drops the variables of a scope, such as a `case` clause or a
  `fn` body, when it leaves the scope. The result maps each variable version
  to its entry. A version that the checker leaves more than once keeps the
  union of its types.
  """
  @spec observing((-> result)) :: {result, map()} when result: term()
  def observing(fun) do
    previous = Process.put(@observed_key, %{})

    try do
      result = fun.()
      {result, Process.get(@observed_key)}
    after
      if previous,
        do: Process.put(@observed_key, previous),
        else: Process.delete(@observed_key)
    end
  end

  @doc """
  Run `fun` without observing the scopes it leaves.
  """
  @spec unobserved((-> result)) :: result when result: term()
  def unobserved(fun) do
    case Process.delete(@observed_key) do
      nil ->
        fun.()

      observed ->
        try do
          fun.()
        after
          Process.put(@observed_key, observed)
        end
    end
  end

  @doc false
  def observe_vars(vars) do
    case Process.get(@observed_key) do
      nil ->
        :ok

      observed ->
        descr = ElixirTypes.Vendored.Elixir1_20.Module.Types.Descr

        observed =
          Enum.reduce(vars, observed, fn {version, var}, observed ->
            Map.update(observed, version, var, fn previous ->
              %{var | type: descr.union(previous.type, var.type)}
            end)
          end)

        Process.put(@observed_key, observed)
        :ok
    end
  end

  defp collect(kind, module, reason) do
    case Process.get(@query_key) do
      nil ->
        false

      diagnostics ->
        Process.put(@query_key, [{kind, {module, reason}} | diagnostics])
        true
    end
  end

  @spec module_error(term(), term(), module(), term()) :: term()
  def module_error(meta, env, module, reason) do
    if collect(:error, module, reason),
      do: :ok,
      else: :elixir_errors.module_error(meta, env, module, reason)
  end

  @spec file_warn(term(), term(), module(), term()) :: term()
  def file_warn(meta, env, module, reason) do
    if collect(:warning, module, reason),
      do: :ok,
      else: :elixir_errors.file_warn(meta, env, module, reason)
  end
end
