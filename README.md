# ElixirTypes

[![CI](https://github.com/doorgan/elixir_types/actions/workflows/ci.yaml/badge.svg?branch=main)](https://github.com/doorgan/elixir_types/actions/workflows/ci.yaml)

Access the types inferred by the Elixir type checker.

This library is intended to be used with older Elixir versions, or as a
placeholder until a public API for set-theoretic types is added to Elixir
itself.

## Installation

Add `:elixir_types` as a dependency to your project's `mix.exs`:

```elixir
defp deps do
  [
    {:elixir_types, github: "doorgan/elixir_types"}
  ]
end
```

### A note on compatibility

ElixirTypes vendors the expander and the type checker from Elixir 1.20 and is
compatible with Elixir 1.15 and later. The types you get are the ones Elixir
1.20 infers, regardless of the Elixir version you are running. Typespecs are
not used.

It doesn't call private modules of the Elixir compiler. It does read the
debug info and the `ExCk` chunk the compiler writes to BEAM files, which are
not public formats.

## Usage

### Function signatures

Use `ElixirTypes.signature/4` to get the inferred signature of a function
from a compiled module:

```elixir
iex> {:ok, signature} = ElixirTypes.signature(Enum, :count, 1)
iex> for {arguments, return} <- signature.clauses do
...>   {Enum.map(arguments, &to_string/1), to_string(return)}
...> end
[{["list(term())"], "integer()"}, {["term()"], "dynamic()"}]
```

`signature.source` tells you where the signature came from:

- `:builtin` - it is defined by the type checker, like the `:erlang` BIFs.
- `:chunk` - the compiler stored it in the module's `ExCk` chunk. Only
  modules compiled with Elixir 1.20 have a chunk we can read.
- `:debug_info` - it was inferred from the module's debug info.

### Types at a position

Use `ElixirTypes.type_at/4` to get the type of a variable or a function call
at a given line and column:

```elixir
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
```

Lines and columns start at 1. The source can be a string or a quoted
expression with `:columns` metadata.

The source doesn't need to be compiled, or even saved. Only the function at
the given position is expanded and type checked, and the rest of the module
is read from its compiled BEAM file if there is one.

Code outside of a function works too, like scripts or ExUnit `test` blocks:

```elixir
iex> source = """
...> map = Map.put(%{id: 1}, :name, "a")
...> map
...> """
iex> {:ok, found} = ElixirTypes.type_at(source, 2, 1)
iex> to_string(found.type)
"%{id: integer(), name: binary()}"
```

Some functions can only be expanded while their module is being compiled,
for example if they call a macro defined in the same module or use `unquote`
fragments. Those are read from the compiled module instead, and
`found.source` is `:beam`.

The possible errors are:

- `{:error, :not_found}` - there is no variable or call at that position.
  Expressions in default arguments are not supported.
- `{:error, :no_types}` - the type checker doesn't type that code, as is the
  case with macros.
- `{:error, :syntax_error}` - the source couldn't be parsed.
- `{:error, {:expand, message}}` - the function couldn't be expanded and
  there is no compiled version of it.

### Working with types

Types are returned as `ElixirTypes.Type` structs. They can be printed and
inspected:

```elixir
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
```

`ElixirTypes.Type.maps/1` returns the maps and structs a type can be, along
with their atom keys. For plain maps the first element is `nil`:

```elixir
iex> ElixirTypes.Type.maps(found.type)
[{URI, [:scheme, :authority, :userinfo, :host, :port, :path, :query, :fragment]}]
```

You can also compare types with `ElixirTypes.Type.subtype?/2` and
`ElixirTypes.Type.compatible?/2`.

### Caching

By default every call parses the source and infers the modules it depends on
from scratch. If you make many calls, like an editor does, create a cache
and a resolver and pass them along:

```elixir
cache = ElixirTypes.Cache.new()
resolver = ElixirTypes.Resolver.Code.new()

ElixirTypes.type_at(source, 4, 5, file: path, cache: cache, resolver: resolver)
```

Both are ETS tables owned by the calling process. When a module is
recompiled, call `ElixirTypes.Resolver.Code.forget/2` so its signatures are
read again.

### Low-level API

If you need the data structures of the type checker itself,
`ElixirTypes.CompilerTypes` exposes the vendored modules:

```elixir
iex> {descriptor, _context} = ElixirTypes.CompilerTypes.infer_expr(quote(do: 1 + 2), __ENV__)
iex> descriptor == ElixirTypes.CompilerTypes.descriptor().integer()
true
```

## Copyright and License

Copyright (c) 2026 Dorgan

Licensed under the Apache License, Version 2.0. See `LICENSE`.

The vendored type checker is source code from the
[Elixir project](https://github.com/elixir-lang/elixir), copyright The
Elixir Team and Plataformatec, also licensed under the Apache License 2.0.
See `NOTICE` for the list of files and how they differ from Elixir v1.20.0.
