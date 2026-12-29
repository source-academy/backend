defmodule CadetWeb.ApiDescriptionTest do
  use ExUnit.Case, async: true

  alias CadetWeb.Router

  # Routes that are deliberately left out of the API description, with the reason.
  @undocumented %{
    {"get", "/.well-known/jwks.json"} => "not under the /v2 base path",
    {"get", "/"} => "a welcome text, not part of the API"
  }

  # Routes of the application's own controllers
  defp routes do
    Enum.filter(Router.__routes__(), fn route ->
      is_atom(route.plug_opts) and String.starts_with?(inspect(route.plug), "CadetWeb.")
    end)
  end

  defp controllers, do: routes() |> Enum.map(& &1.plug) |> Enum.uniq()

  # The path as the description writes it, without the names of the parameters
  # A route starts with the base path, /v2, which the description leaves out
  defp normalise_route(path), do: path |> String.replace_prefix("/v2", "") |> normalise()

  defp normalise(path) do
    path
    |> String.replace(~r/[:*]\w+|\{\w+\}/, "{}")
    |> case do
      "" -> "/"
      path -> path
    end
  end

  defp annotation(route) do
    function = :"swagger_path_#{route.plug_opts}"
    Code.ensure_loaded!(route.plug)

    if function_exported?(route.plug, function, 1) do
      route.plug |> apply(function, [route]) |> PhoenixSwagger.to_json()
    end
  end

  # {verb, path as written, operation} for every annotated action
  defp operations do
    for route <- Enum.uniq_by(routes(), &{&1.plug, &1.plug_opts}),
        document = annotation(route),
        {path, verbs} <- document || %{},
        {verb, operation} <- verbs,
        do: {verb, path, operation}
  end

  defp references(%{"$ref" => "#/definitions/" <> name}), do: [name]
  defp references(map) when is_map(map), do: map |> Map.values() |> Enum.flat_map(&references/1)
  defp references(list) when is_list(list), do: Enum.flat_map(list, &references/1)
  defp references(_), do: []

  test "every route is described, or listed with a reason" do
    described = MapSet.new(operations(), fn {verb, path, _} -> {verb, normalise(path)} end)

    missing =
      for route <- routes(),
          verb = to_string(route.verb),
          not Map.has_key?(@undocumented, {verb, route.path}),
          not MapSet.member?(described, {verb, normalise_route(route.path)}),
          do: "#{verb} #{route.path}"

    assert missing == []
  end

  test "the list of undescribed routes is up to date" do
    existing = MapSet.new(routes(), &{to_string(&1.verb), &1.path})

    assert Enum.reject(Map.keys(@undocumented), &MapSet.member?(existing, &1)) == []
  end

  test "nothing is described that is not a route" do
    routed = MapSet.new(routes(), &{to_string(&1.verb), normalise_route(&1.path)})

    unrouted =
      for controller <- controllers(),
          {function, 1} <- controller.__info__(:functions),
          "swagger_path_" <> action <- [to_string(function)],
          not Enum.any?(routes(), &(&1.plug == controller and to_string(&1.plug_opts) == action)),
          do: "#{inspect(controller)}.#{action}"

    wrong_path =
      for {verb, path, _} <- operations(),
          not MapSet.member?(routed, {verb, normalise(path)}),
          do: "#{verb} #{path}"

    assert unrouted ++ wrong_path == []
  end

  test "every operation has a response" do
    assert for(
             {verb, path, operation} <- operations(),
             operation["responses"] in [nil, %{}],
             do: "#{verb} #{path}"
           ) == []
  end

  test "the parameters of every operation are consistent" do
    problems =
      for {verb, path, operation} <- operations(),
          parameters = operation["parameters"] || [],
          problem <- parameter_problems(path, parameters),
          do: "#{verb} #{path}: #{problem}"

    assert problems == []
  end

  defp parameter_problems(path, parameters) do
    in_path = ~r/\{(\w+)\}/ |> Regex.scan(path) |> Enum.map(&List.last/1) |> Enum.sort()
    declared = for %{"in" => "path", "name" => name} <- parameters, do: name
    bodies = Enum.filter(parameters, &(&1["in"] == "body"))

    Enum.reject(
      [
        Enum.sort(declared) != in_path &&
          "path parameters are #{inspect(in_path)}, declared #{inspect(declared)}",
        length(bodies) > 1 && "more than one body parameter",
        Enum.any?(bodies, &(not structured?(&1["schema"]))) &&
          "the body must be described as an object, an array or a reference"
      ],
      &(&1 == false)
    )
  end

  defp structured?(%{"$ref" => _}), do: true
  defp structured?(%{"type" => type}), do: type in ["object", "array"]
  defp structured?(_), do: false

  defp definitions_by_controller do
    for controller <- controllers(),
        Code.ensure_loaded!(controller),
        function_exported?(controller, :swagger_definitions, 0) do
      PhoenixSwagger.to_json(controller.swagger_definitions())
    end
  end

  defp types(map = %{}) do
    own = if is_binary(map["type"]), do: [map["type"]], else: []
    own ++ (map |> Map.values() |> Enum.flat_map(&types/1))
  end

  defp types(list) when is_list(list), do: Enum.flat_map(list, &types/1)
  defp types(_), do: []

  test "only the types of Swagger 2.0 are used" do
    documents = [Enum.map(operations(), &elem(&1, 2)), definitions_by_controller()]
    allowed = ~w(array boolean file integer number object string)

    assert Enum.uniq(types(documents)) -- allowed == []
  end

  # The definitions of all controllers share one namespace, so one would silently replace another.
  test "a definition that two controllers give is the same in both" do
    conflicting =
      definitions_by_controller()
      |> Enum.flat_map(&Map.to_list/1)
      |> Enum.uniq()
      |> Enum.frequencies_by(&elem(&1, 0))
      |> Enum.filter(fn {_, count} -> count > 1 end)

    assert conflicting == []
  end

  test "every referenced definition exists" do
    definitions = Enum.reduce(definitions_by_controller(), %{}, &Map.merge(&2, &1))

    referenced =
      Enum.flat_map(operations(), fn {_, _, operation} -> references(operation) end) ++
        references(definitions)

    assert referenced |> Enum.uniq() |> Enum.reject(&Map.has_key?(definitions, &1)) == []
  end
end
