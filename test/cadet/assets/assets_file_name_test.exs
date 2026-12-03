defmodule Cadet.Assets.AssetsFileNameTest do
  @moduledoc """
  Asset names are appended to the course's own prefix, so names with path
  segments that could resolve outside it are refused before any storage call.
  """
  use ExUnit.Case, async: false

  import Mock

  alias Cadet.Assets.Assets

  @bad_names [
    "../other.png",
    "a/../../other.png",
    "./x.png",
    "a//b.png",
    "a\\..\\b.png",
    "..",
    "a/.."
  ]

  test "upload refuses names with dot or empty segments" do
    for name <- @bad_names do
      assert Assets.upload_to_s3(%{path: "unused"}, "1/", "testFolder", name) ==
               {:error, {:bad_request, "Invalid file name"}},
             "accepted #{inspect(name)}"
    end
  end

  test "delete refuses names with dot or empty segments" do
    for name <- @bad_names do
      assert Assets.delete_object("1/", "testFolder", name) ==
               {:error, {:bad_request, "Invalid file name"}},
             "accepted #{inspect(name)}"
    end
  end

  test "ordinary and nested names still reach storage" do
    with_mock ExAws, request: fn _ -> {:error, :not_found} end do
      for name <- ["x.png", "a/b/c.png", ".hidden.png", "..png", "a b/c-d_e.png"] do
        assert Assets.delete_object("1/", "testFolder", name) ==
                 {:error, {:not_found, "File not found"}},
               "rejected #{inspect(name)}"
      end

      assert_called_exactly(ExAws.request(:_), 5)
    end
  end

  test "empty name keeps its existing message" do
    assert Assets.delete_object("1/", "testFolder", "") ==
             {:error, {:bad_request, "Empty file name"}}
  end
end
