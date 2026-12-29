[
  # A catch-all clause of the vendored checker, as it is in Elixir v1.20.0.
  {"lib/elixir_types/vendor/elixir_1_20/module/descr.ex", :pattern_match_cov},
  # The vendored expander has branches for a module that is being compiled.
  # CompilerSupport answers that none is, so these branches never run.
  ~r/^src\/elixir_types_1_20_/
]
