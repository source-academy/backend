defmodule CadetWeb.Plug.ExamAccessCoverageTest do
  @moduledoc """
  Requires all user API routes to pass through authentication and the exam guard.
  Device provisioning uses device secrets rather than a user's identity.
  """
  use ExUnit.Case, async: true

  @device_provisioning ~w(cert key client_id mqtt_endpoint)

  test "every user API route uses the guarded authentication pipeline" do
    public = Enum.map(@device_provisioning, &"/v2/devices/:secret/#{&1}")

    for route <- CadetWeb.Router.__routes__(), String.starts_with?(route.path, "/v2/") do
      if route.verb == :get and route.path in public do
        assert route.plug == CadetWeb.DevicesController
      else
        path = Regex.replace(~r/[:*]\w+/, route.path, "1")

        info =
          Phoenix.Router.route_info(
            CadetWeb.Router,
            String.upcase(to_string(route.verb)),
            path,
            "localhost"
          )

        assert :auth in info.pipe_through,
               "#{route.verb} #{route.path} bypasses the exam guard"
      end
    end
  end
end
