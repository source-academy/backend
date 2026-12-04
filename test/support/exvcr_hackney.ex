defmodule Cadet.Test.ExVCRHackney do
  @moduledoc """
  ExVCR adapter for hackney 2 and later, used as
  `use ExVCR.Mock, adapter: Cadet.Test.ExVCRHackney`.

  `ExVCR.Adapter.Hackney` replays a recorded response the way hackney 1 returned
  it: `{:ok, status, headers, ref}`, with the body fetched later through
  `:hackney.body(ref)`, unless the request asked for `with_body`. From hackney 2
  on, `:hackney.request/5` always returns `{:ok, status, headers, body}` (the
  `with_body` option is ignored), and httpoison 3 and ex_aws 2.8 rely on that.
  This adapter is `ExVCR.Adapter.Hackney` with that one difference: a cached
  response is always replayed with its body inline.

  Recording new cassettes is unchanged (it is delegated as is), except that
  `filter_sensitive_data` is no longer applied to response bodies while recording:
  ExVCR applies it in its `:hackney.body/1` hook, which hackney 2 and later never
  call. No filters are configured today; if one is added, check recorded bodies.
  """

  alias ExVCR.Adapter.Hackney

  defmacro __using__(opts) do
    quote do
      use ExVCR.Adapter.Hackney, unquote(opts)
    end
  end

  defdelegate module_name, to: Hackney
  defdelegate target_methods, to: Hackney
  defdelegate target_methods(recorder), to: Hackney
  defdelegate generate_keys_for_request(request), to: Hackney
  defdelegate hook_response_from_server(response), to: Hackney
  defdelegate get_response_value_from_cache(response), to: Hackney
  defdelegate default_stub_params(key), to: Hackney
  defdelegate convert_from_string(string), to: Hackney
  defdelegate convert_to_string(request, response), to: Hackney
  defdelegate parse_request_body(request_body), to: Hackney

  @doc """
  Returns a cached response with its body inline, as hackney 2 and later do.
  """
  def hook_response_from_cache(_request, response), do: response
end
