defmodule ElixirTypes do
  @moduledoc """
  Access to the Elixir type checker outside a compilation.

  The package vendors the Elixir 1.20 type checker and exposes its results.
  It does not read typespecs and it does not add inference of its own. The
  low-level compiler API is available through `ElixirTypes.CompilerTypes`.
  """

  alias ElixirTypes.{Signature, TypeAt}

  @doc """
  Return the signature the type checker assigns to `module.function/arity`.

  The checker signature comes from the first source that has one:

  1. The signatures the type core defines, such as `:erlang` BIFs.
  2. The `ExCk` chunk, when its checker version matches the snapshot.
  3. The module debug info, inferred again with the vendored checker.

  ## Options

  * `:sources` - the sources to try, in order. Defaults to
    `[:builtin, :chunk, :debug_info]`.

  It also accepts the `:cache` and `:resolver` options of `type_at/4`.
  """
  @spec signature(module(), atom(), arity(), keyword()) ::
          {:ok, Signature.t()} | {:error, Signature.error()}
  def signature(module, function, arity, options \\ [])
      when is_atom(module) and is_atom(function) and is_integer(arity) and arity >= 0 do
    Signature.fetch(module, function, arity, options)
  end

  @doc """
  Return the type the checker assigns to the symbol at `line` and `column`
  of `source`.

  `source` is the text of an Elixir file, or its quoted form with `:columns`
  metadata. The symbol is a variable, a function call, or a function
  capture. Lines and columns are 1-based, and the position may be anywhere
  in the symbol's name.

  The query expands the clauses of the function at the position with the
  compiler's expander and checks them with the vendored checker. It does not
  compile the source. The other definitions of the module come from its
  compiled BEAM when one exists. See `ElixirTypes.TypeAt` for when the
  compiled definition stands for the source one.

  ## Options

  * `:file` - the file name of the source. Defaults to `"nofile"`.
  * `:cache` - an `ElixirTypes.Cache` that keeps the inference of compiled
    modules between queries.
  * `:resolver` - an `ElixirTypes.Resolver` that supplies remote signatures.
    Defaults to a fresh `ElixirTypes.Resolver.Code` that is deleted after
    the call.
  """
  @spec type_at(String.t() | Macro.t(), pos_integer(), pos_integer(), keyword()) ::
          {:ok, TypeAt.t()} | {:error, TypeAt.error()}
  def type_at(source, line, column, options \\ [])
      when is_integer(line) and line > 0 and is_integer(column) and column > 0 do
    TypeAt.fetch(source, line, column, options)
  end
end
