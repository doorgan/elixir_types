# ElixirTypes

[![CI](https://github.com/doorgan/elixir_types/actions/workflows/ci.yaml/badge.svg?branch=main)](https://github.com/doorgan/elixir_types/actions/workflows/ci.yaml)

Functions to read the types that the Elixir type checker infers.

The Elixir compiler infers types when it compiles a module, and it has no
public API to read them. `ElixirTypes` runs the same checker outside a
compilation. It returns the signature of a function, or the type of a
variable or a call at a position of a source file.

The package vendors the type checker of Elixir 1.20 and runs on Elixir 1.15
and later. Every type comes from the checker. The package does not read
typespecs and does not add inference of its own.

This library is intended for older Elixir versions, and as a placeholder
until Elixir itself has a public API for its set-theoretic types.

## Installation

Add `:elixir_types` as a dependency to your project's `mix.exs`:

```elixir
defp deps do
  [
    {:elixir_types, github: "doorgan/elixir_types"}
  ]
end
```

## Signatures

`ElixirTypes.signature/4` returns the signature of a function of a compiled
module. Each clause pairs the types of the arguments with the type of the
result:

    iex> {:ok, signature} = ElixirTypes.signature(Enum, :count, 1)
    iex> for {arguments, return} <- signature.clauses do
    ...>   {Enum.map(arguments, &to_string/1), to_string(return)}
    ...> end
    [{["list(term())"], "integer()"}, {["term()"], "dynamic()"}]

The signature comes from the first of these sources that has one, and
`signature.source` names it:

  * `:builtin` - the checker defines the signature itself, as it does for
    the functions of `:erlang`

  * `:chunk` - the compiler stored the signature in the `ExCk` chunk of the
    module. Only Elixir 1.20 writes a chunk that the vendored checker reads

  * `:debug_info` - the checker infers the signature from the debug info of
    the module, which holds its expanded definitions

A signature inferred from debug info can differ from the one the compiler
stored. The compiler only knows the modules it compiled before the module.
The inference from debug info knows every module on the code path.

The result is an error when no source has a signature:

    iex> ElixirTypes.signature(Enum, :unknown, 1)
    {:error, :undefined_function}

## Types at a position

`ElixirTypes.type_at/4` returns the type of the variable, the call or the
capture at a line and a column of a source. Both start at 1, and the column
can be anywhere in the name:

    iex> source = """
    ...> defmodule Cart do
    ...>   def total(items) do
    ...>     prices = Enum.map(items, & &1.price)
    ...>     count = length(prices)
    ...>     %{count: count, first: hd(prices)}
    ...>   end
    ...> end
    ...> """
    iex> {:ok, found} = ElixirTypes.type_at(source, 4, 5)
    iex> {found.kind, found.name, to_string(found.type)}
    {:variable, :count, "integer()"}
    iex> {:ok, found} = ElixirTypes.type_at(source, 4, 13)
    iex> {found.kind, found.name, to_string(found.type)}
    {:call, {:erlang, :length, 1}, "integer()"}

The source is the text of a file or its quoted form. It can have changes
that were never compiled, because the query compiles nothing:

  1. It finds the definition at the position, and builds the environment of
     that definition from the `alias`, `import`, `require` and `use` of the
     module body.

  2. It expands the clauses of the definition with the expander of the
     compiler. The expander runs macros.

  3. It checks the clause at the position. The other definitions of the
     module come from its compiled BEAM, when there is one.

Code outside a definition is checked as the body of a function. This is the
case for a script, for the expressions of a module body, and for the block
of a macro call that defines a function, such as `test` of ExUnit:

    iex> source = """
    ...> map = Map.put(%{id: 1}, :name, "a")
    ...> map
    ...> """
    iex> {:ok, found} = ElixirTypes.type_at(source, 2, 1)
    iex> to_string(found.type)
    "%{id: integer(), name: binary()}"

### Definitions that do not expand

Some definitions only expand while their module compiles: those that call a
macro of the same module, read an attribute whose value is not a literal, or
use `unquote` fragments. Module body code can also generate definitions that
the source does not spell out.

For these, the query checks the definition that the compiled module stores
in its debug info, when the function starts at the same position in the
source and in the BEAM. `found.source` is then `:beam` and not `:source`.

### Errors

  * `{:error, :not_found}` - no variable or call is at the position.
    Expressions in default arguments are also not found, because the compiler
    checks them in clauses of their own

  * `{:error, :no_types}` - the checker gives no types to the clause, as for
    a macro

  * `{:error, :syntax_error}` - the source does not parse

  * `{:error, {:expand, message}}` - the definition does not expand, and no
    compiled definition stands for it

## Types

A type is an `ElixirTypes.Type`. `to_string/1` and `inspect/1` print it as
the checker prints it:

    iex> source = """
    ...> defmodule Link do
    ...>   def parse(text) do
    ...>     uri = URI.parse(text)
    ...>     uri
    ...>   end
    ...> end
    ...> """
    iex> {:ok, found} = ElixirTypes.type_at(source, 4, 5)
    iex> found.type
    #ElixirTypes.Type<dynamic(%URI{})>

`ElixirTypes.Type.maps/1` returns the maps and the structs that the type can
be, with their atom keys. The struct is `nil` for a map:

    iex> ElixirTypes.Type.maps(found.type)
    [{URI, [:scheme, :authority, :userinfo, :host, :port, :path, :query, :fragment]}]

`ElixirTypes.Type.subtype?/2` and `ElixirTypes.Type.compatible?/2` compare
two types with the rules of the checker.

## Caches

A query without options parses the source, decodes the debug info and
infers the modules it needs each time. Two tables that the caller owns keep
this work between queries:

    cache = ElixirTypes.Cache.new()
    resolver = ElixirTypes.Resolver.Code.new()

    ElixirTypes.type_at(source, 4, 5, file: path, cache: cache, resolver: resolver)
    ElixirTypes.type_at(source, 9, 7, file: path, cache: cache, resolver: resolver)

`ElixirTypes.Cache` keeps parsed sources by file and content, and the
inference of a compiled module by the MD5 of its BEAM.

`ElixirTypes.Resolver.Code` gives the checker the exports and the signatures
of the other modules on the code path. Call
`ElixirTypes.Resolver.Code.forget/2` for a module that was compiled again.
`ElixirTypes.Resolver` is the behaviour for a resolver of your own.

## Elixir versions

The checker is the one of Elixir 1.20 on every supported Elixir version.
Three things differ on the older ones:

  * A module that Elixir 1.19 or older compiled has no signatures that the
    checker can read. They are inferred from its debug info on the first
    query that needs them

  * Elixir 1.15 stores no columns in debug info, so a compiled definition
    never stands for a source definition there

  * The types are those that Elixir 1.20 infers, also when the project
    compiles with an older Elixir

The package calls private modules of the Elixir compiler, such as the
expander. A new Elixir version can change them, so the package supports the
versions that its tests run on.

## The checker itself

`ElixirTypes.CompilerTypes` gives access to the vendored checker: the
descriptors of types, and the inference of expressions, patterns and
modules. Its functions take and return the data of the Elixir compiler:

    iex> {descriptor, _context} = ElixirTypes.CompilerTypes.infer_expr(quote(do: 1 + 2), __ENV__)
    iex> descriptor == ElixirTypes.CompilerTypes.descriptor().integer()
    true

## Copyright and License

Copyright (c) 2026 Dorgan

Licensed under the Apache License, Version 2.0. See `LICENSE`.

The vendored type checker is source code of the
[Elixir project](https://github.com/elixir-lang/elixir), copyright The
Elixir Team and Plataformatec, also under the Apache License 2.0. `NOTICE`
lists the files and how they differ from Elixir v1.20.0.
