# The snapshot reads the signatures of a compiler with its checker version,
# and debug info has columns since Elixir 1.16.
exclude =
  cond do
    match?({:ok, _chunk}, ElixirTypes.Resolver.Code.checker_chunk(Enum)) -> []
    Version.match?(System.version(), ">= 1.16.0") -> [:stored_signatures]
    true -> [:stored_signatures, :compiled_columns]
  end

ExUnit.start(exclude: exclude)
