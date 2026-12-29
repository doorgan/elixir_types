[
  # A catch-all clause of the vendored checker, as it is in Elixir.
  {"lib/elixir_types/vendor/module/descr.ex", :pattern_match_cov},
  # The vendored expander has branches for a module that is being compiled.
  # CompilerSupport answers that none is, so these branches never run.
  ~r/^src\/elixir_types_/
]
