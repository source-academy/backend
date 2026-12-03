defmodule Cadet.Updater.XMLParserUntrustedTest do
  @moduledoc """
  Uploaded assessment XML must not be able to declare entities.
  """
  use Cadet.DataCase

  import Cadet.Factory
  import ExUnit.CaptureLog

  alias Cadet.Assessments.Assessment
  alias Cadet.Updater.XMLParser

  setup do
    course = insert(:course)
    config = insert(:assessment_config, %{course: course})
    %{course: course, config: config}
  end

  test "external entity declarations are rejected", %{course: course, config: config} do
    path = Path.join(System.tmp_dir!(), "xxe_probe_#{System.unique_integer([:positive])}.txt")
    File.write!(path, "PROBE_CONTENT")
    on_exit(fn -> File.rm(path) end)

    xml = """
    <?xml version="1.0"?>
    <!DOCTYPE CONTENT [<!ENTITY probe SYSTEM "file:///#{String.replace(path, "\\", "/")}">]>
    <CONTENT><TASK kind="mission" number="XXE1" title="&probe;" access="public"></TASK></CONTENT>
    """

    capture_log(fn ->
      assert {:error, {:bad_request, message}} = XMLParser.parse_xml(xml, course.id, config.id)
      assert message =~ "Invalid XML"
    end)

    refute Repo.get_by(Assessment, number: "XXE1")
  end

  test "internal entity expansion is rejected", %{course: course, config: config} do
    xml = """
    <?xml version="1.0"?>
    <!DOCTYPE CONTENT [<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;">]>
    <CONTENT><TASK kind="mission" number="XXE2" title="&b;" access="public"></TASK></CONTENT>
    """

    capture_log(fn ->
      assert {:error, {:bad_request, _}} = XMLParser.parse_xml(xml, course.id, config.id)
    end)

    refute Repo.get_by(Assessment, number: "XXE2")
  end
end
