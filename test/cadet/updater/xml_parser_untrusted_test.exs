defmodule Cadet.Updater.XMLParserUntrustedTest do
  @moduledoc """
  Uploaded assessment XML must not be able to declare entities or make the
  server read external DTDs.

  On OTP 27+ xmerl already refuses entity declarations, so the entity tests
  pass without the parse option too; they describe the required behaviour. The
  external-DTD test does depend on the option on OTP 28, where xmerl would
  otherwise read the named file.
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

  # A DTD file the server must never open. Its content is deliberately not
  # valid DTD syntax, so if a runtime did read it, parsing would fail with a
  # scan error from inside the file rather than with the refused fetch.
  defp write_dtd_probe do
    path = Path.join(System.tmp_dir!(), "dtd_probe_#{System.unique_integer([:positive])}.dtd")
    File.write!(path, "this is not a DTD")
    on_exit(fn -> File.rm(path) end)
    "file:///" <> String.replace(path, "\\", "/")
  end

  test "an external DTD named in the DOCTYPE is never read", %{course: course, config: config} do
    uri = write_dtd_probe()

    xml =
      ~s(<?xml version="1.0"?><!DOCTYPE CONTENT SYSTEM "#{uri}">) <>
        ~s(<CONTENT><TASK kind="mission" number="DTD1" title="t" access="public"/></CONTENT>)

    {result, _log} = with_log(fn -> XMLParser.parse_xml(xml, course.id, config.id) end)

    # OTP 28 would fetch the file; the fetch must be refused. OTP 29+ skips
    # external DTDs by default, so the document gets past parsing instead.
    case result do
      {:error, {:bad_request, "Invalid XML" <> message}} ->
        assert message =~ "error_fetching_DTD"
        assert message =~ "no external entity allowed"

      other ->
        refute match?({:error, {_, "Invalid XML" <> _}}, other)
    end
  end

  test "a parameter entity is never loaded", %{course: course, config: config} do
    uri = write_dtd_probe()

    xml =
      ~s(<?xml version="1.0"?><!DOCTYPE CONTENT [<!ENTITY % probe SYSTEM "#{uri}"> %probe;]>) <>
        ~s(<CONTENT><TASK kind="mission" number="DTD2" title="t" access="public"/></CONTENT>)

    {result, _log} = with_log(fn -> XMLParser.parse_xml(xml, course.id, config.id) end)

    assert {:error, {:bad_request, "Invalid XML" <> message}} = result
    refute message =~ "this is not a DTD"
    refute Repo.get_by(Assessment, number: "DTD2")
  end

  test "an internal DOCTYPE without entities parses like the same document without it", %{
    course: course,
    config: config
  } do
    body = ~s(<CONTENT><TASK/></CONTENT>)

    {plain, _} = with_log(fn -> XMLParser.parse_xml(body, course.id, config.id) end)

    {with_doctype, _} =
      with_log(fn ->
        XMLParser.parse_xml(
          ~s(<!DOCTYPE CONTENT [<!ELEMENT CONTENT ANY>]>#{body}),
          course.id,
          config.id
        )
      end)

    assert with_doctype == plain
  end
end
