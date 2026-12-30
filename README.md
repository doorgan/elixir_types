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
    {:elixir_types, "~> 0.3"}
  ]
end
```

## Usage

Use `ElixirTypes.signature/4` to get the inferred signature of a function
from a compiled module:

```elixir
iex> {:ok, signature} = ElixirTypes.signature(Atom, :to_string, 1)
iex> [{[argument], result}] = signature.clauses
iex> {to_string(argument), to_string(result)}
{"atom()", "binary()"}
```

Use `ElixirTypes.type_at/4` to get the type of a variable or a function call
at a given line and column:

```elixir
iex> source = """
...> map = Map.put(%{id: 1}, :name, "a")
...> map
...> """
iex> {:ok, found} = ElixirTypes.type_at(source, 2, 1)
iex> to_string(found.type)
"%{id: integer(), name: binary()}"
```

See the [documentation](https://hexdocs.pm/elixir_types) for the options,
the functions of `ElixirTypes.Type` and the cache.

## Copyright and License

Copyright (c) 2026 Dorgan

Licensed under the Apache License, Version 2.0. See `LICENSE`.

The expander and the type checker of this library are source code from the
[Elixir project](https://github.com/elixir-lang/elixir), copyright The
Elixir Team and Plataformatec, also licensed under the Apache License 2.0.
See `NOTICE` for the list of files and how they differ from Elixir.
