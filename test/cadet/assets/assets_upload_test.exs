defmodule Cadet.Assets.AssetsUploadTest do
  # Not async: uploads go to a local fake S3 (Cadet.Test.FakeS3), and ExVCR tests mock
  # :hackney globally while they run.
  use ExUnit.Case, async: false

  alias Cadet.Assets.Assets
  alias Cadet.Test.FakeS3

  test "upload ok file" do
    fake = FakeS3.start()

    assert Assets.upload_to_s3(
             build_upload("test/fixtures/upload.png"),
             prefix(1),
             "testFolder",
             "test1.png"
           ) ===
             "https://#{bucket()}.s3.amazonaws.com/courses-test/1/testFolder/test1.png"

    FakeS3.assert_uploaded(
      fake,
      "/#{bucket()}/courses-test/1/testFolder/test1.png",
      File.read!("test/fixtures/upload.png")
    )
  end

  test "an upload whose completion response starts with keep-alive whitespace succeeds" do
    fake = FakeS3.start(keep_alive_whitespace: true)
    path = "/#{bucket()}/courses-test/1/testFolder/test2.png"

    assert Assets.upload_to_s3(
             build_upload("test/fixtures/upload.png"),
             prefix(1),
             "testFolder",
             "test2.png"
           ) ===
             "https://#{bucket()}.s3.amazonaws.com/courses-test/1/testFolder/test2.png"

    # The response could not be parsed, so the object was checked for (a second HEAD).
    assert [
             {"HEAD", ^path, _, _},
             {"POST", ^path, %{"uploads" => _}, _},
             {"PUT", ^path, _, _},
             {"POST", ^path, %{"uploadId" => _}, _},
             {"HEAD", ^path, _, _}
           ] = FakeS3.requests(fake)
  end

  defp build_upload(path, content_type \\ "image/png") do
    %Plug.Upload{path: path, filename: Path.basename(path), content_type: content_type}
  end

  defp bucket, do: :cadet |> Application.fetch_env!(:uploader) |> Keyword.get(:assets_bucket)

  defp prefix(course_id), do: "#{Assets.assets_prefix()}#{course_id}/"
end
