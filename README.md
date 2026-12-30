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

## Usage

### Function signatures

Use `ElixirTypes.signature/4` to get the inferred signature of a function
from a compiled module:

```elixir
iex> {:ok, signature} = ElixirTypes.signature(Enum, :count, 1)
iex> for {arguments, return} <- signature.clauses do
...>   {Enum.map(arguments, &to_string/1), to_string(return)}
...> end
[
  {["list(term())"], "integer()"},
  {["not empty_list() and not non_empty_list(term(), term())"], "dynamic()"}
]
```

`signature.source` tells you where the signature came from:

- `:builtin` - it is defined by the type checker, like the `:erlang` BIFs.
- `:chunk` - the compiler stored it in the module's `ExCk` chunk.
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

The source can be ahead of the compiled module, with changes of its own. The
function at the given position is expanded and type checked, and the rest of
the module is read from its compiled BEAM file if there is one.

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

- `{:error, :not_found}` - the position is outside of a variable or a call.
  This is also returned for expressions in default arguments.
- `{:error, :no_types}` - the position is in code the type checker skips,
  like macros.
- `{:error, :syntax_error}` - the source has a syntax error.
- `{:error, {:expand, message}}` - expanding the function failed with
  `message`.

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
`ElixirTypes.Type.compatible?/2`, and read the atoms and the keyword keys of a
type with `ElixirTypes.Type.atoms/1` and `ElixirTypes.Type.keyword_keys/1`.

### Caching

By default every call parses the source and infers the modules it depends on
from scratch. If you make many calls, like an editor does, create a cache
and pass it along:

```elixir
cache = ElixirTypes.Cache.new()

ElixirTypes.type_at(source, 4, 5, file: path, cache: cache)
```

The cache is owned by the calling process. When a module is recompiled, call
`ElixirTypes.Cache.forget/2` so its signatures are read again.

The first query on a module infers the signatures of the functions it calls.
To do that work ahead of the query, for example when a file is opened, call
`ElixirTypes.Cache.warm/2` with the modules of the file. A call to
`ElixirTypes.signature/4` with `sources: [:cache]` then reads the signature
from the cache at once.

### Low-level API

If you need the data structures of the type checker itself,
`ElixirTypes.CompilerTypes` exposes its modules:

```elixir
iex> {descriptor, _context} = ElixirTypes.CompilerTypes.infer_expr(quote(do: 1 + 2), __ENV__)
iex> descriptor == ElixirTypes.CompilerTypes.descriptor().integer()
true
```

## Copyright and License

Copyright (c) 2026 Dorgan

Licensed under the Apache License, Version 2.0. See `LICENSE`.

The expander and the type checker of this library are source code from the
[Elixir project](https://github.com/elixir-lang/elixir), copyright The
Elixir Team and Plataformatec, also licensed under the Apache License 2.0.
See `NOTICE` for the list of files and how they differ from Elixir.
