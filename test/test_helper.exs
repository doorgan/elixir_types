# The compiler stores signatures the snapshot reads since Elixir 1.20, and
# columns in debug info since Elixir 1.16.
exclude =
  cond do
    Version.match?(System.version(), ">= 1.20.0") -> []
    Version.match?(System.version(), ">= 1.16.0") -> [:stored_signatures]
    true -> [:stored_signatures, :compiled_columns]
  end

ExUnit.start(exclude: exclude)
