defmodule ElixirTypes.TypeAt do
  @moduledoc """
  The type of a variable or a function call, returned by
  `ElixirTypes.type_at/4`.

      iex> source = \"""
      ...> defmodule Cart do
      ...>   def total(items) do
      ...>     count = length(items)
      ...>     count * 2
      ...>   end
      ...> end
      ...> \"""
      iex> {:ok, found} = ElixirTypes.type_at(source, 3, 15)
      iex> {found.kind, found.name, found.line, found.column, found.source}
      {:call, {:erlang, :length, 1}, 3, 13, :source}
      iex> found.type
      #ElixirTypes.Type<integer()>

  ## Fields

  * `:kind` - `:variable` for a variable, or `:call` for a function call or
    a function capture.
  * `:name` - the name of the variable, or `{module, function, arity}` for a
    call.
  * `:line`, `:column` - where the name starts in the source, counted
    from 1.
  * `:type` - the `ElixirTypes.Type` of the variable, or of the result of
    the call.
  * `:source` - which definition of the function was type checked:
    * `:source` - the one in the given source.
    * `:beam` - the one in the debug info of the compiled module. It is used
      for a function that can only be expanded while its module is being
      compiled, when the compiled function is at the same position.
  """

  alias ElixirTypes.{Inference, Source, Type}
  alias ElixirTypes.Vendored.Module.Types.{Descr, Expr}

  @enforce_keys [:kind, :name, :line, :column, :type, :source]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          kind: :variable | :call,
          name: atom() | {module(), atom(), arity()},
          line: pos_integer(),
          column: pos_integer(),
          type: Type.t(),
          source: :source | :beam
        }

  @type error :: :syntax_error | :not_found | :no_types | {:expand, String.t()}

  # Forms the compiler expands that are not calls.
  @not_calls [:->, :when | Enum.map(Kernel.SpecialForms.__info__(:macros), &elem(&1, 0))]

  @doc false
  @spec fetch(String.t() | Macro.t(), pos_integer(), pos_integer(), keyword()) ::
          {:ok, t()} | {:error, error()}
  def fetch(source, line, column, options) do
    with {:ok, [found]} <- query(source, line, column, options), do: {:ok, found}
  end

  @doc false
  @spec variables(String.t() | Macro.t(), pos_integer(), keyword()) ::
          {:ok, [t()]} | {:error, error()}
  def variables(source, line, options), do: query(source, line, :variables, options)

  # The target is a column, or `:variables` for every variable of the clause
  defp query(source, line, target, options) do
    file = Keyword.get(options, :file, "nofile")

    with {:ok, ast} <- Source.parse(source, file, options) do
      case locate(ast, line, target, file, options) do
        {:ok, location} -> from_definition(location, line, target, options)
        {:done, result} -> {:ok, result}
        {:error, :not_found} -> from_blocks(ast, line, target, file, options)
        error -> error
      end
    end
  end

  defp from_definition(location, line, target, options) do
    cond do
      location.kind in [:defmacro, :defmacrop] ->
        {:error, :no_types}

      location.index == nil ->
        {:error, :not_found}

      true ->
        case Source.expand(location) do
          {:ok, clauses} -> from_source(location, clauses, line, target, options)
          {:error, _reason} = error -> from_beam(location, line, target, options, error)
        end
    end
  end

  # Code outside a definition is checked as the body of a function
  defp from_blocks(ast, line, target, file, options) do
    ast
    |> Source.locate_blocks(line, file)
    |> Enum.find_value({:error, :not_found}, fn location ->
      with {:ok, clauses} <- Source.expand(location),
           {:ok, result} <- from_source(location, clauses, line, target, options) do
        {:ok, result}
      else
        _ -> nil
      end
    end)
  end

  defp locate(ast, line, target, file, options) do
    case Source.locate(ast, line, file) do
      {:error, {:outside_definitions, module}} ->
        from_compiled_module(module, line, target, options)

      result ->
        result
    end
  end

  # Definitions that module body code generates, for example in a `for`,
  # exist only in the compiled module, at the positions of the code that
  # generated them.
  defp from_compiled_module(module, line, target, options) do
    with {:ok, compiled} <- Inference.compiled(module, options),
         definitions = Inference.definitions(compiled, options),
         {:ok, fun_arity, index, symbols} <- find_compiled(definitions, line, target) do
      location = %{fun_arity: fun_arity, index: index}
      check = {compiled, &Inference.definition(compiled, &1, options), compiled}

      case infer(check, location, symbols, target, :beam, options) do
        {:ok, result} -> {:done, result}
        error -> error
      end
    else
      _ -> {:error, :not_found}
    end
  end

  # The compiler stores clauses whose body is `super` for default arguments.
  # They repeat the positions of the clause that defines the function.
  defp find_compiled(definitions, line, target) do
    Enum.find_value(definitions, {:error, :not_found}, fn {fun_arity, _, _, clauses} ->
      clauses
      |> Enum.with_index()
      |> Enum.find_value(fn
        {{_meta, _args, [], {:super, _, _}}, _index} ->
          nil

        {{meta, args, guards, body}, index} ->
          ast = [args, guards, body]

          with true <- target != :variables or covers_line?(meta, ast, line),
               {:ok, symbols} <- find(ast, line, target) do
            {:ok, fun_arity, index, symbols}
          else
            _ -> nil
          end
      end)
    end)
  end

  # A clause covers the lines from its head to its last node
  defp covers_line?(meta, ast, line) do
    first = meta[:line]
    is_integer(first) and line >= first and line <= last_line(ast, first)
  end

  defp last_line({left, meta, right}, last) when is_list(meta) do
    last = if is_integer(meta[:line]), do: max(meta[:line], last), else: last
    last_line(right, last_line(left, last))
  end

  defp last_line(node, last) when is_tuple(node), do: node |> Tuple.to_list() |> last_line(last)
  defp last_line(node, last) when is_list(node), do: Enum.reduce(node, last, &last_line/2)
  defp last_line(_node, last), do: last

  # The module's other definitions come from its compiled BEAM, when there
  # is one. The definition at the position comes from the source.
  defp from_source(location, clauses, line, target, options) do
    %{module: module, kind: kind, fun_arity: fun_arity} = location
    {meta, _args, _guards, _body} = hd(clauses)
    {_meta, args, guards, body} = Enum.at(clauses, location.index)
    definition = {fun_arity, kind, meta, clauses}

    with {:ok, symbols} <- find([args, guards, body], line, target) do
      check =
        case Inference.compiled(module, options) do
          {:ok, compiled} ->
            find_def = fn
              ^fun_arity -> definition
              other -> Inference.definition(compiled, other, options)
            end

            {compiled, find_def, compiled}

          {:error, _reason} ->
            find_def = fn
              ^fun_arity -> definition
              _other -> false
            end

            {%{module: module, file: location.env.file, attributes: []}, find_def, nil}
        end

      infer(check, location, symbols, target, :source, options)
    end
  end

  # The compiled clause stands for the source clause when the function
  # starts at the same position in both.
  defp from_beam(location, line, target, options, error) do
    %{module: module, fun_arity: fun_arity, index: index} = location

    with {:ok, compiled} <- Inference.compiled(module, options),
         {_, _kind, _meta, clauses} <- Inference.definition(compiled, fun_arity, options),
         {meta, args, guards, body} <- Enum.at(clauses, index),
         true <-
           {meta[:line], meta[:column]} == Source.head_position(Enum.at(location.forms, index)),
         {:ok, symbols} <- find([args, guards, body], line, target) do
      check = {compiled, &Inference.definition(compiled, &1, options), compiled}
      infer(check, location, symbols, target, :beam, options)
    else
      _ -> error
    end
  end

  defp infer({module, find_def, compiled}, location, symbols, target, source, options) do
    %{fun_arity: fun_arity, index: index} = location

    Inference.infer_clause(module, find_def, compiled, fun_arity, index, options, fn stack,
                                                                                     context ->
      found =
        for symbol <- symbols,
            {:ok, descr} <- [symbol_type(symbol, stack, context)],
            do: build(symbol, module.module, descr, source)

      if found == [] and target != :variables, do: {:error, :no_types}, else: {:ok, found}
    end)
  end

  defp symbol_type({:variable, _name, version, _node}, _stack, context) do
    case context.vars do
      %{^version => %{type: type}} -> {:ok, type}
      _ -> {:error, :no_types}
    end
  end

  defp symbol_type({:call, _name, _version, node}, stack, context) do
    {type, _context} = Expr.of_expr(node, Descr.term(), node, stack, context)
    {:ok, type}
  end

  defp build({kind, name, _version, node}, module, descr, source) do
    {line, column} = position(node)

    name =
      case name do
        {nil, function, arity} -> {module, function, arity}
        name -> name
      end

    %__MODULE__{
      kind: kind,
      name: name,
      line: line,
      column: column,
      type: Type.new(descr),
      source: source
    }
  end

  defp find(ast, _line, :variables) do
    symbols =
      ast
      |> variable_symbols()
      |> Enum.uniq_by(fn {:variable, _name, version, node} -> {version, position(node)} end)
      |> Enum.sort_by(fn {:variable, _name, _version, node} -> position(node) end)

    {:ok, symbols}
  end

  defp find(ast, line, column) do
    case symbol_at(ast, line, column) do
      nil -> {:error, :not_found}
      symbol -> {:ok, [symbol]}
    end
  end

  defp variable_symbols(node) do
    case symbol(node) do
      {{:variable, _name, _version, variable} = symbol, _skip?} ->
        if match?(
             {line, column} when is_integer(line) and is_integer(column),
             position(variable)
           ),
           do: [symbol],
           else: []

      {_call, true} ->
        []

      _other ->
        case node do
          {left, meta, right} when is_list(meta) ->
            variable_symbols(left) ++ variable_symbols(right)

          node when is_tuple(node) ->
            node |> Tuple.to_list() |> variable_symbols()

          node when is_list(node) ->
            Enum.flat_map(node, &variable_symbols/1)

          _leaf ->
            []
        end
    end
  end

  # Expanded definitions are not always valid quoted expressions, for example
  # an expanded `quote`, so the walk goes through any tuple or list.
  defp symbol_at(node, line, column) do
    case symbol(node) do
      {symbol, skip?} ->
        cond do
          covers?(node, line, column) -> symbol
          skip? -> nil
          true -> children_symbol_at(node, line, column)
        end

      nil ->
        children_symbol_at(node, line, column)
    end
  end

  defp children_symbol_at({left, meta, right}, line, column) when is_list(meta) do
    symbol_at(left, line, column) || symbol_at(right, line, column)
  end

  defp children_symbol_at(node, line, column) when is_tuple(node) do
    node |> Tuple.to_list() |> children_symbol_at(line, column)
  end

  defp children_symbol_at(node, line, column) when is_list(node) do
    Enum.find_value(node, &symbol_at(&1, line, column))
  end

  defp children_symbol_at(_node, _line, _column), do: nil

  # Returns the symbol a node represents and whether its children are part
  # of it. A capture covers the call it names, which has no arguments.
  defp symbol({:&, meta, [{:/, _, [{{:., _, [module, function]}, _, []}, arity]}]} = node)
       when is_list(meta) and is_atom(module) and is_atom(function) and is_integer(arity) do
    {{:call, {module, function, arity}, nil, node}, true}
  end

  defp symbol({:&, meta, [{:/, _, [{function, _, nil}, arity]}]} = node)
       when is_list(meta) and is_atom(function) and is_integer(arity) do
    {{:call, {nil, function, arity}, nil, node}, true}
  end

  defp symbol({name, meta, context} = node)
       when is_atom(name) and is_list(meta) and is_atom(context) do
    case Keyword.fetch(meta, :version) do
      {:ok, version} -> {{:variable, name, version, node}, false}
      :error -> nil
    end
  end

  defp symbol({{:., _, [module, function]}, meta, args} = node)
       when is_atom(module) and is_atom(function) and is_list(meta) and is_list(args) do
    {{:call, {module, function, length(args)}, nil, node}, false}
  end

  defp symbol({function, meta, args} = node)
       when is_atom(function) and is_list(meta) and is_list(args) and function not in @not_calls do
    {{:call, {nil, function, length(args)}, nil, node}, false}
  end

  defp symbol(_node), do: nil

  defp covers?(node, line, column) do
    case position(node) do
      {^line, start} when is_integer(start) ->
        column >= start and column < start + String.length(Atom.to_string(name(node)))

      _ ->
        false
    end
  end

  defp position({:&, _, [{:/, _, [call, _arity]}]}), do: position(call)
  defp position({_, meta, _}), do: {meta[:line], meta[:column]}

  defp name({:&, _, [{:/, _, [call, _arity]}]}), do: name(call)
  defp name({{:., _, [_module, function]}, _, _}), do: function
  defp name({name, _, _}), do: name
end
