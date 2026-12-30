defmodule ElixirTypes do
  @moduledoc """
  Access the types inferred by the Elixir type checker.

  `signature/4` returns the inferred signature of a function from a compiled
  module:

      iex> {:ok, signature} = ElixirTypes.signature(String, :to_integer, 1)
      iex> [{[argument], result}] = signature.clauses
      iex> {to_string(argument), to_string(result)}
      {"binary()", "integer()"}

  `type_at/4` returns the type of a variable or a function call at a
  position in source code:

      iex> source = \"""
      ...> defmodule Cart do
      ...>   def total(items) do
      ...>     prices = Enum.map(items, & &1.price)
      ...>     count = length(prices)
      ...>     %{count: count, first: hd(prices)}
      ...>   end
      ...> end
      ...> \"""
      iex> {:ok, found} = ElixirTypes.type_at(source, 4, 5)
      iex> {found.name, to_string(found.type)}
      {:count, "integer()"}

  Types are `ElixirTypes.Type` structs, which can be printed and compared.

  Each call parses the source and infers the modules it depends on. Pass an
  `ElixirTypes.Cache` to keep that work between calls.

  The data structures of the type checker itself are available through
  `ElixirTypes.CompilerTypes`.
  """

  alias ElixirTypes.{Signature, TypeAt}

  @doc """
  Returns the signature the type checker infers for `module.function/arity`.

  The module must be compiled. The clauses of the signature pair the types of
  the arguments with the type of the result:

      iex> {:ok, signature} = ElixirTypes.signature(:erlang, :abs, 1)
      iex> for {arguments, result} <- signature.clauses do
      ...>   {Enum.map(arguments, &to_string/1), to_string(result)}
      ...> end
      [{["integer()"], "integer()"}, {["float()"], "float()"}]
      iex> Enum.map(signature.domain, &to_string/1)
      ["float() or integer()"]
      iex> signature.source
      :builtin

  The signature of a function with a single clause that calls
  `:erlang.atom_to_binary/1`:

      iex> {:ok, signature} = ElixirTypes.signature(Atom, :to_string, 1)
      iex> [{[argument], result}] = signature.clauses
      iex> {to_string(argument), to_string(result)}
      {"atom()", "binary()"}
      iex> signature.kind
      :infer

  See `ElixirTypes.Signature` for the fields.

  ## Options

  * `:sources` - where to look for the signature, in order. Defaults to
    `[:builtin, :chunk, :debug_info]`, and the first source that has the
    signature is used:
    * `:builtin` - the signatures the type checker defines, like the ones of
      the `:erlang` BIFs.
    * `:chunk` - the signatures the compiler stored in the module's `ExCk`
      chunk. They are used when the compiler has the same type checker
      version as this package.
    * `:debug_info` - the signatures inferred from the module's debug info.
    * `:cache` - the signatures that the `:cache` holds already. A call with
      `sources: [:cache]` only reads them, so it returns at once. Fill the
      cache with `ElixirTypes.Cache.warm/2`.
  * `:cache` - an `ElixirTypes.Cache` that keeps the inferred modules
    between calls.

  ## Errors

  * `{:error, :module_not_found}` - the BEAM file of the module was not found.
  * `{:error, :undefined_function}` - the module has no such function.
  * `{:error, :no_debug_info}` - the module was compiled without the debug
    info of Elixir, like the modules of Erlang/OTP.
  * `{:error, :no_signature}` - the type checker has no signature for the
    function.
  * `{:error, :not_inferred}` - the `:cache` source is still to infer the
    function.

  For example:

      iex> ElixirTypes.signature(Enum, :unknown, 1)
      {:error, :undefined_function}
      iex> ElixirTypes.signature(:lists, :reverse, 1)
      {:error, :no_debug_info}

  """
  @spec signature(module(), atom(), arity(), keyword()) ::
          {:ok, Signature.t()} | {:error, Signature.error()}
  def signature(module, function, arity, options \\ [])
      when is_atom(module) and is_atom(function) and is_integer(arity) and arity >= 0 do
    Signature.fetch(module, function, arity, options)
  end

  @doc """
  Returns the type of the variable or the function call at `line` and
  `column` of `source`.

  `source` is the text of an Elixir file, or its quoted form with `:columns`
  metadata. Lines and columns start at 1, and the position may be anywhere
  in the name of the variable or the function:

      iex> source = \"""
      ...> defmodule Cart do
      ...>   def total(items) do
      ...>     prices = Enum.map(items, & &1.price)
      ...>     count = length(prices)
      ...>     %{count: count, first: hd(prices)}
      ...>   end
      ...> end
      ...> \"""
      iex> {:ok, found} = ElixirTypes.type_at(source, 4, 5)
      iex> {found.kind, found.name, to_string(found.type)}
      {:variable, :count, "integer()"}
      iex> {:ok, found} = ElixirTypes.type_at(source, 4, 15)
      iex> {found.kind, found.name, to_string(found.type)}
      {:call, {:erlang, :length, 1}, "integer()"}

  For a call, the type is the type of its result. See `ElixirTypes.TypeAt`
  for the fields.

  The source can be ahead of the compiled module, with changes of its own.
  The function at the position is expanded and type checked, and the rest of
  the module is read from its compiled BEAM file if there is one.

  Code outside of a function works too, like scripts or ExUnit `test`
  blocks:

      iex> source = \"""
      ...> map = Map.put(%{id: 1}, :name, "a")
      ...> map
      ...> \"""
      iex> {:ok, found} = ElixirTypes.type_at(source, 2, 1)
      iex> found.type
      #ElixirTypes.Type<%{id: integer(), name: binary()}>

  Some functions can only be expanded while their module is being compiled,
  for example if they call a macro defined in the same module or use
  `unquote` fragments. Those are read from the compiled module instead, and
  `found.source` is `:beam`.

  ## Options

  * `:file` - the file name of the source. Defaults to `"nofile"`.
  * `:cache` - an `ElixirTypes.Cache` that keeps the parsed source and the
    inferred modules between calls.

  ## Errors

  * `{:error, :not_found}` - the position is outside of a variable or a
    call. This is also returned for expressions in default arguments.
  * `{:error, :no_types}` - the position is in code the type checker skips,
    like macros.
  * `{:error, :syntax_error}` - the source has a syntax error.
  * `{:error, {:expand, message}}` - expanding the function failed with
    `message`.

  For example:

      iex> ElixirTypes.type_at("defmodule Cart do\\nend\\n", 1, 1)
      {:error, :not_found}
      iex> ElixirTypes.type_at("def (", 1, 1)
      {:error, :syntax_error}

  """
  @spec type_at(String.t() | Macro.t(), pos_integer(), pos_integer(), keyword()) ::
          {:ok, TypeAt.t()} | {:error, TypeAt.error()}
  def type_at(source, line, column, options \\ [])
      when is_integer(line) and line > 0 and is_integer(column) and column > 0 do
    TypeAt.fetch(source, line, column, options)
  end

  @doc """
  Returns the types of all the variables of the function at `line`.

  The function is type checked once. The result has one
  `ElixirTypes.TypeAt` for each place a variable is written in the clause at
  `line`, in the order of the source:

      iex> source = \"""
      ...> defmodule Cart do
      ...>   def total(items) do
      ...>     count = length(items)
      ...>     %{count: count, first: hd(items)}
      ...>   end
      ...> end
      ...> \"""
      iex> {:ok, variables} = ElixirTypes.variables_at(source, 3)
      iex> for variable <- variables do
      ...>   {variable.name, variable.line, variable.column, to_string(variable.type)}
      ...> end
      [
        {:items, 2, 13, "dynamic(non_empty_list(term()))"},
        {:count, 3, 5, "integer()"},
        {:items, 3, 20, "dynamic(non_empty_list(term()))"},
        {:count, 4, 14, "integer()"},
        {:items, 4, 31, "dynamic(non_empty_list(term()))"}
      ]

  It takes the options of `type_at/4` and returns its errors.
  """
  @spec variables_at(String.t() | Macro.t(), pos_integer(), keyword()) ::
          {:ok, [TypeAt.t()]} | {:error, TypeAt.error()}
  def variables_at(source, line, options \\ []) when is_integer(line) and line > 0 do
    TypeAt.variables(source, line, options)
  end
end
