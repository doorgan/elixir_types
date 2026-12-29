defmodule ElixirTypes.Signature do
  @moduledoc """
  The signature the Elixir type checker assigns to a remote function.

  `kind` is `:strong` for signatures defined by the type core and `:infer`
  for signatures inferred from the function body. `domain` is the union of
  all argument types per position, or `nil` when the checker has none.
  Each clause pairs argument types with the return type.

  `source` tells where the signature came from:

  * `:builtin` - the type core defines it, for example `:erlang` BIFs.
  * `:chunk` - the `ExCk` chunk written by the compiler.
  * `:debug_info` - the type core inferred it from the module debug info.
  """

  alias ElixirTypes.{CompilerSnapshot, Inference, Resolver, Type}

  @enforce_keys [:module, :function, :arity, :kind, :domain, :clauses, :source]
  defstruct @enforce_keys

  @type source :: :builtin | :chunk | :debug_info

  @type t :: %__MODULE__{
          module: module(),
          function: atom(),
          arity: arity(),
          kind: :infer | :strong,
          domain: [Type.t()] | nil,
          clauses: [{[Type.t()], Type.t()}],
          source: source()
        }

  @type error ::
          :module_not_found | :undefined_function | :no_debug_info | :no_signature

  @sources [:builtin, :chunk, :debug_info]

  @doc false
  @spec fetch(module(), atom(), arity(), keyword()) :: {:ok, t()} | {:error, error()}
  def fetch(module, function, arity, options) do
    sources = Keyword.get(options, :sources, @sources)

    Enum.reduce_while(sources, {:error, :module_not_found}, fn source, error ->
      case fetch_from(source, module, function, arity, options) do
        {:ok, signature} ->
          {:halt, {:ok, build(module, function, arity, signature, source)}}

        {:error, reason} ->
          {:cont, merge_error(error, reason)}
      end
    end)
  end

  defp fetch_from(:builtin, module, function, arity, _options) do
    case CompilerSnapshot.builtin_signature(module, function, arity) do
      :none -> {:error, :module_not_found}
      signature -> {:ok, signature}
    end
  end

  defp fetch_from(:chunk, module, function, arity, _options) do
    case Resolver.Code.checker_chunk(module) do
      {:ok, contents} -> chunk_signature(contents, function, arity)
      :error -> {:error, :module_not_found}
    end
  end

  defp fetch_from(:debug_info, module, function, arity, options) do
    with {:ok, map, md5} <- Inference.debug_info(module, options) do
      if List.keymember?(map.definitions, {function, arity}, 0) do
        {signatures, _local_sigs} = Inference.infer_module(map, md5, options)

        case Map.fetch(signatures, {function, arity}) do
          {:ok, signature} -> {:ok, signature}
          :error -> {:error, :no_signature}
        end
      else
        {:error, :undefined_function}
      end
    end
  end

  defp chunk_signature(contents, function, arity) do
    case List.keyfind(contents.exports, {function, arity}, 0) do
      {_function_arity, %{sig: {kind, _, _} = signature}} when kind in [:infer, :strong] ->
        {:ok, signature}

      {_function_arity, _info} ->
        {:error, :no_signature}

      nil ->
        {:error, :undefined_function}
    end
  end

  # Report the most specific reason any source gave.
  @error_rank [:module_not_found, :no_debug_info, :undefined_function, :no_signature]

  defp merge_error({:error, current}, reason) do
    rank = &Enum.find_index(@error_rank, fn error -> error == &1 end)
    if rank.(reason) > rank.(current), do: {:error, reason}, else: {:error, current}
  end

  defp build(module, function, arity, {kind, domain, clauses}, source) do
    %__MODULE__{
      module: module,
      function: function,
      arity: arity,
      kind: kind,
      domain: domain && Enum.map(domain, &Type.new/1),
      clauses:
        Enum.map(clauses, fn {arguments, return} ->
          {Enum.map(arguments, &Type.new/1), Type.new(return)}
        end),
      source: source
    }
  end
end
