# Compares the signatures the running Elixir infers for the modules of our
# dependencies with the signatures ElixirTypes infers for them, and writes
# the differences to a Markdown report.
#
#     mix run scripts/compare_signatures.exs report.md
#
# The compiler infers a module with the signatures of the modules compiled
# before it, and ElixirTypes infers the modules a function calls first. The
# dependencies are compiled again until their signatures stay the same, so
# both sides know the signatures of every module.

[report] = System.argv()

apps = [:bunt, :credo, :earmark_parser, :ex_doc, :file_system, :jason, :makeup, :nimble_parsec]

options = [
  sources: [:debug_info],
  cache: ElixirTypes.Cache.new(),
  resolver: ElixirTypes.Resolver.Code.new()
]

print = fn clauses, to_string ->
  for {arguments, return} <- clauses do
    "(#{Enum.map_join(arguments, ", ", to_string)}) -> #{to_string.(return)}"
  end
end

chunk = fn module ->
  {^module, binary, _path} = :code.get_object_code(module)

  with {:ok, {^module, [{~c"ExCk", chunk}]}} <- :beam_lib.chunks(binary, [~c"ExCk"]),
       {version, %{exports: exports}} <- :erlang.binary_to_term(chunk) do
    {version, exports}
  else
    _ -> {nil, []}
  end
end

compile = fn app ->
  File.cd!(Mix.Project.deps_paths()[app], fn ->
    {:ok, modules, _diagnostics} =
      "lib/**/*.ex"
      |> Path.wildcard()
      |> Kernel.ParallelCompiler.compile_to_path(Application.app_dir(app, "ebin"),
        return_diagnostics: true
      )

    modules
  end)
end

stored = fn modules ->
  for module <- modules,
      {_version, exports} = chunk.(module),
      {{function, arity}, %{sig: {_kind, _domain, clauses}}} <- exports do
    signature = print.(clauses, &Module.Types.Descr.to_quoted_string/1)
    {Exception.format_mfa(module, function, arity), {module, function, arity}, signature}
  end
end

inferred = fn {module, function, arity} ->
  case ElixirTypes.signature(module, function, arity, options) do
    {:ok, signature} -> print.(signature.clauses, &to_string/1)
    {:error, reason} -> ["error: #{inspect(reason)}"]
  end
end

Code.put_compiler_option(:ignore_module_conflict, true)
Code.put_compiler_option(:infer_signatures, [:elixir | apps])

{expected, rounds} =
  nil
  |> Stream.iterate(fn _previous -> stored.(Enum.flat_map(apps, compile)) end)
  |> Stream.drop(1)
  |> Stream.with_index(1)
  |> Enum.reduce_while(nil, fn
    {signatures, round}, signatures -> {:halt, {signatures, round}}
    {signatures, _round}, _previous -> {:cont, signatures}
  end)

IO.puts("The signatures of the compiler stay the same after #{rounds} compilations.")

differences =
  for {name, mfa, signature} <- expected,
      actual = inferred.(mfa),
      actual != signature,
      do: {name, signature, actual}

{elixir_version, _exports} = chunk.(Enum)
vendored_version = ElixirTypes.CompilerSnapshot.checker_version()
elixir = "Elixir #{System.version()} (#{System.build_info()[:revision]})"

summary =
  "#{length(differences)} of #{length(expected)} signatures differ on #{elixir}. " <>
    "It writes the checker version `#{elixir_version}` and ElixirTypes vendors `#{vendored_version}`."

sections =
  for {name, signature, actual} <- differences do
    """
    ### `#{name}`

    ```text
    Elixir:
    #{Enum.map_join(signature, "\n", &("  " <> &1))}
    ElixirTypes:
    #{Enum.map_join(actual, "\n", &("  " <> &1))}
    ```
    """
  end

File.write!(report, Enum.join([summary | sections], "\n\n"))
IO.puts(summary)
if differences != [], do: System.halt(1)
