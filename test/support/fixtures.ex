defmodule ElixirTypes.Fixtures.Cursor do
  @moduledoc false

  def classify(value) do
    case value do
      count when is_integer(count) ->
        doubled = count * 2
        {:integer, doubled}

      text when is_binary(text) ->
        size = String.length(text)
        {:text, size}

      _other ->
        :unknown
    end
  end

  def pipeline(items) do
    items
    |> Enum.map(fn item -> item + 1 end)
    |> length()
  end

  def name(%URI{host: host}), do: host
  def name(other) when is_atom(other), do: Atom.to_string(other)

  def countdown(0), do: :done
  def countdown(n) when n > 0, do: countdown(n - 1)

  def total(list), do: sum(list, 0)

  defp sum([head | tail], acc), do: sum(tail, acc + head)
  defp sum([], acc), do: acc

  defmacro twice(expr), do: quote(do: {unquote(expr), unquote(expr)})
end

defmodule ElixirTypes.Fixtures.Struct do
  @moduledoc false
  defstruct [:name, count: 0]

  @limit 10

  def new(name), do: %__MODULE__{name: name}

  def bump(%__MODULE__{count: count} = struct) when count < @limit do
    %{struct | count: count + 1}
  end

  def label(struct), do: describe(struct.name)

  defp describe(name) when is_binary(name), do: name
  defp describe(_name), do: "unknown"
end

defmodule ElixirTypes.Fixtures.Helpers do
  @moduledoc false

  @callback name() :: String.t()

  defmacro __using__(_opts) do
    quote do
      @behaviour ElixirTypes.Fixtures.Helpers
      import ElixirTypes.Fixtures.Helpers
      alias ElixirTypes.Fixtures.Struct
    end
  end

  def shout(text) when is_binary(text), do: String.upcase(text)
end

defmodule ElixirTypes.Fixtures.Outer do
  @moduledoc false
  use ElixirTypes.Fixtures.Helpers

  @pattern ~r/a+/

  defmodule Inner do
    @moduledoc false
    def make, do: Struct.new("inner")
  end

  @impl true
  def name, do: "outer"

  def call_inner, do: Inner.make()

  def matches?(text), do: Regex.match?(@pattern, text)

  def loud(text), do: shout(text)
end

defimpl String.Chars, for: ElixirTypes.Fixtures.Struct do
  def to_string(%{name: name}) when is_binary(name), do: name
end

defmodule ElixirTypes.Fixtures.Generated do
  @moduledoc false

  for {name, value} <- [one: 1, two: 2] do
    def unquote(name)(arg), do: {arg, unquote(value)}
  end
end

defmodule ElixirTypes.Fixtures.Cycle do
  @moduledoc false

  def even?(0), do: true
  def even?(n), do: odd?(n - 1)

  def odd?(0), do: false
  def odd?(n), do: even?(n - 1)

  def parity(n), do: if(even?(n), do: :even, else: :odd)
end
