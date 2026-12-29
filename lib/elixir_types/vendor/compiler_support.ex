# credo:disable-for-next-line Credo.Check.Readability.ModuleNames
defmodule ElixirTypes.Vendored.CompilerSupport do
  @moduledoc """
  What the vendored expander and type checker need from outside themselves.

  They are the same on every Elixir version, and they run
  outside a compilation. This module answers what they ask of a compilation,
  and it has the functions that older Elixir versions do not have.
  """

  @spec new_env(module(), String.t()) :: Macro.Env.t()
  def new_env(module, file) do
    %{:elixir_types_env.new() | module: module, file: file}
  end

  @doc """
  Expand one function clause the way the compiler expands a `def` clause.

  `env` is the environment of the definition, with `function` set. The
  clause is `{meta, args, guards, body}` as the compiler stores it, with
  defaults removed from `args`. Expansion runs macros but compiles nothing.
  """
  @spec expand_def_clause(tuple(), Macro.Env.t()) :: tuple()
  def expand_def_clause(clause, %Macro.Env{} = env) do
    :elixir_types_clauses.def(clause, :elixir_types_env.env_to_ex(env), env)
  end

  @numbered [:case, :cond, :receive, :try, :for, :with, :fn]

  @doc """
  Give an expanded clause the form the vendored expander gives it.

  The expander numbers the `case`, `cond`, `receive`, `try`, `for`, `with`
  and `fn` expressions, the `_` variables and the matches of a clause with
  the counter that numbers its variables. A match gets its number after its
  two sides. The checker reads these numbers. A module that an older Elixir
  compiled has clauses without some of them.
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
      Macro.traverse(
        [args, guards, body],
        last + 1,
        fn
          {name, meta, args}, next
          when is_list(meta) and
                 ((name in @numbered and is_list(args)) or (name == :_ and is_atom(args))) ->
            number({name, meta, args}, next)

          node, next ->
            {node, next}
        end,
        fn
          {:=, meta, [_left, _right]} = node, next when is_list(meta) -> number(node, next)
          node, next -> {node, next}
        end
      )

    {meta, args, guards, body}
  end

  defp number({name, meta, args}, next) do
    if Keyword.has_key?(meta, :version),
      do: {{name, meta, args}, next},
      else: {{name, [{:version, next} | meta], args}, next + 1}
  end

  @spec expand(Macro.t(), Macro.Env.t()) :: {Macro.t(), Macro.Env.t()}
  def expand(ast, %Macro.Env{} = env) do
    {expanded, _state, expanded_env} =
      :elixir_types_expand.expand(ast, :elixir_types_env.env_to_ex(env), env)

    {expanded, expanded_env}
  end

  @spec fetch_export(term(), module(), atom(), non_neg_integer(), boolean()) :: term()
  def fetch_export({ElixirTypes.Resolver, resolver, state}, module, function, arity, force?) do
    resolver.fetch_export(state, module, function, arity, force?)
  end

  ## Answers to the expander and the checker

  @spec compiler_option(:on_undefined_variable | :relative_paths) :: :raise | true
  def compiler_option(:on_undefined_variable), do: :raise
  def compiler_option(:relative_paths), do: true

  @spec is_bootstrap() :: false
  # credo:disable-for-next-line Credo.Check.Readability.PredicateFunctionNames
  def is_bootstrap, do: false

  @spec next_counter(module() | nil) :: integer()
  def next_counter(_module), do: :erlang.unique_integer()

  # The definitions and the struct of a module that is being compiled are in
  # its data tables. Outside a compilation there are none.
  @spec data_tables(module()) :: no_return()
  def data_tables(_module), do: :erlang.error(:badarg)

  @spec super(keyword(), module(), {atom(), arity()}, Macro.Env.t()) :: no_return()
  def super(_meta, module, _function, _env), do: data_tables(module)

  @spec local_for(keyword(), atom(), arity(), [atom()], Macro.Env.t()) :: false
  def local_for(_meta, _name, _arity, _kinds, _env), do: false

  @spec external_for(keyword(), module(), atom(), arity(), [atom()]) :: false
  def external_for(_meta, _module, _name, _arity, _kinds), do: false

  @spec ensure_compiled(module(), atom(), atom(), term()) :: :not_found
  def ensure_compiled(_module, _kind, _mode, _position), do: :not_found

  @spec file_error(keyword(), Macro.Env.t() | binary(), module(), term()) :: no_return()
  def file_error(meta, file, module, reason) when is_binary(file),
    do: file_error(meta, %{file: file, line: 0}, module, reason)

  def file_error(meta, env, module, reason) do
    raise CompileError,
      file: env.file,
      line: Keyword.get(meta, :line, env.line),
      description: IO.chardata_to_string(module.format_error(reason))
  end

  # The compiler goes on after these errors to report more than one. A query
  # has no use for the rest of an expansion that failed.
  @spec function_error(keyword(), Macro.Env.t() | binary(), module(), term()) :: no_return()
  def function_error(meta, env, module, reason), do: file_error(meta, env, module, reason)

  @spec module_error(keyword(), Macro.Env.t() | binary(), module(), term()) :: no_return()
  def module_error(meta, env, module, reason), do: file_error(meta, env, module, reason)

  @spec file_warn(term(), term(), module(), term()) :: :ok
  def file_warn(_meta, _env, _module, _reason), do: :ok

  # The lexical tracker of a compilation records these to warn about unused
  # aliases, requires and imports.
  @spec warn_alias(pid(), keyword(), module(), module()) :: :ok
  def warn_alias(_tracker, _meta, _alias, _module), do: :ok

  @spec warn_require(pid(), keyword(), module(), module()) :: :ok
  def warn_require(_tracker, _meta, _module, _alias), do: :ok

  @spec add_import(pid(), module(), term(), keyword(), boolean()) :: :ok
  def add_import(_tracker, _module, _only, _meta, _warn), do: :ok

  @spec checker_error(term(), term(), module(), term()) :: :ok
  def checker_error(_meta, _env, _module, _reason), do: :ok

  @spec prefix(atom()) :: String.t()
  def prefix(prefix), do: "#{prefix}:"

  @spec hint_for_missing_module(module(), atom(), arity()) :: String.t()
  def hint_for_missing_module(_module, _function, _arity), do: ""

  @spec hint_for_loaded_module(module(), atom(), arity()) :: String.t()
  def hint_for_loaded_module(_module, _function, _arity), do: ""

  @spec keyword?(term()) :: boolean()
  def keyword?([{key, _value} | rest]) when is_atom(key) do
    case Atom.to_charlist(key) do
      [?E, ?l, ?i, ?x, ?i, ?r, ?.] ++ _ -> false
      _ -> keyword?(rest)
    end
  end

  def keyword?([]), do: true
  def keyword?(_other), do: false

  ## Functions that older Elixir versions do not have

  @spec quoted_to_algebra(Macro.t()) :: Inspect.Algebra.t()
  if Version.match?(System.version(), ">= 1.17.0") do
    def quoted_to_algebra(quoted), do: Code.quoted_to_algebra(quoted, escape: false)
  else
    # The formatter of these versions prints a function type in the form the
    # parser gives it, a list with the arrow.
    def quoted_to_algebra(quoted) do
      quoted
      |> Macro.prewalk(fn
        {:__block__, [], [[{:->, _meta, [_args, _return]}] = fun]} -> fun
        node -> node
      end)
      |> Code.quoted_to_algebra(escape: false)
    end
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
  if Version.match?(System.version(), ">= 1.18.0") do
    def color(doc, color), do: Inspect.Algebra.color(doc, color)
    def fold(docs, fun), do: Inspect.Algebra.fold(docs, fun)
  else
    def color(doc, _color), do: doc
    def fold(docs, fun), do: Inspect.Algebra.fold_doc(docs, fun)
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
        descr = ElixirTypes.Vendored.Module.Types.Descr

        observed =
          Enum.reduce(vars, observed, fn {version, var}, observed ->
            Map.update(observed, version, var, fn previous ->
              %{var | type: descr.opt_union(previous.type, var.type)}
            end)
          end)

        Process.put(@observed_key, observed)
        :ok
    end
  end
end
