defmodule ElixirTypes.Signature do
  @moduledoc """
  The signature of a function, returned by `ElixirTypes.signature/4`.

      iex> {:ok, signature} = ElixirTypes.signature(:erlang, :abs, 1)
      iex> {signature.module, signature.function, signature.arity}
      {:erlang, :abs, 1}
      iex> for {arguments, result} <- signature.clauses do
      ...>   {Enum.map(arguments, &to_string/1), to_string(result)}
      ...> end
      [{["integer()"], "integer()"}, {["float()"], "float()"}]
      iex> Enum.map(signature.domain, &to_string/1)
      ["float() or integer()"]
      iex> {signature.kind, signature.source}
      {:strong, :builtin}

  ## Fields

  * `:module`, `:function`, `:arity` - the function.
  * `:clauses` - a list of `{arguments, result}`, with one type per argument.
    A call returns the result of the clauses its arguments match.
  * `:domain` - one type per argument, with all the values the function
    accepts in that position. It is `nil` for a signature with one clause,
    whose arguments are the domain.
  * `:kind` - `:strong` if the type checker defines the signature, or
    `:infer` if it was inferred from the body of the function.
  * `:source` - where the signature came from:
    * `:builtin` - it is defined by the type checker, like the ones of the
      `:erlang` BIFs.
    * `:chunk` - the compiler stored it in the module's `ExCk` chunk.
    * `:debug_info` - it was inferred from the module's debug info.
    * `:cache` - it was read from an `ElixirTypes.Cache`.
  """

  alias ElixirTypes.{CompilerSnapshot, Exports, Inference, Type}

  @enforce_keys [:module, :function, :arity, :kind, :domain, :clauses, :source]
  defstruct @enforce_keys

  @type source :: :builtin | :chunk | :debug_info | :cache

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
          :module_not_found
          | :undefined_function
          | :no_debug_info
          | :no_signature
          | :not_inferred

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
    case Exports.checker_chunk(module) do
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

  defp fetch_from(:cache, module, function, arity, options) do
    case Keyword.fetch(options, :cache) do
      {:ok, cache} -> Exports.cached(cache.signatures, module, function, arity)
      :error -> {:error, :not_inferred}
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
  @error_rank [
    :module_not_found,
    :not_inferred,
    :no_debug_info,
    :undefined_function,
    :no_signature
  ]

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
