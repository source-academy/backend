defmodule Cadet.Updater.XMLParserUntrustedTest do
  @moduledoc """
  Uploaded assessment XML must not be able to declare entities.

  On OTP 28+ xmerl already refuses entity declarations, so the two rejection
  tests pass even without the parse option; they describe the required
  behaviour. The last test checks the option does not reject a legitimate
  DOCTYPE.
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

  test "external DTDs and parameter entities are not loaded", %{
    course: course,
    config: config
  } do
    # If the server loaded this file, `&t;` would expand to its content.
    path = Path.join(System.tmp_dir!(), "dtd_probe_#{System.unique_integer([:positive])}.dtd")
    File.write!(path, ~s(<!ENTITY t "LOADED_FROM_DISK">))
    on_exit(fn -> File.rm(path) end)
    uri = "file:///" <> String.replace(path, "\\", "/")

    for doctype <- [
          ~s(<!DOCTYPE CONTENT SYSTEM "#{uri}">),
          ~s(<!DOCTYPE CONTENT [<!ENTITY % probe SYSTEM "#{uri}"> %probe;]>)
        ] do
      xml =
        ~s(<?xml version="1.0"?>#{doctype}) <>
          ~s(<CONTENT><TASK kind="mission" number="DTD1" title="&t;" access="public"/></CONTENT>)

      # Depending on the runtime the DTD is either refused ("Invalid XML") or
      # never read; either way the upload fails and nothing from the file is used.
      {result, log} = with_log(fn -> XMLParser.parse_xml(xml, course.id, config.id) end)
      assert {:error, {:bad_request, _}} = result
      refute inspect(result) =~ "LOADED_FROM_DISK"
      refute log =~ "LOADED_FROM_DISK"
    end

    refute Repo.get_by(Assessment, number: "DTD1")
  end

  test "an internal DOCTYPE without entities is still accepted", %{
    course: course,
    config: config
  } do
    xml =
      ~s(<?xml version="1.0"?><!DOCTYPE CONTENT [<!ELEMENT CONTENT ANY>]><CONTENT><TASK/></CONTENT>)

    capture_log(fn ->
      result = XMLParser.parse_xml(xml, course.id, config.id)
      refute match?({:error, {_, "Invalid XML" <> _}}, result), inspect(result)
    end)
  end
end
