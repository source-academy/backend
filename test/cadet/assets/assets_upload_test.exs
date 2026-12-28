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

  test "a failed completion is not reported as success when the key holds other content" do
    FakeS3.start(keep_alive_whitespace: true, stored_etag: "0123456789abcdef0123456789abcdef-1")

    outcome =
      try do
        Assets.upload_to_s3(
          build_upload("test/fixtures/upload.png"),
          prefix(1),
          "testFolder",
          "test3.png"
        )
      rescue
        _ -> :raised
      catch
        :exit, _ -> :exited
      end

    assert outcome in [:raised, :exited]
  end

  describe "multipart_etag/1" do
    @tag :tmp_dir
    test "matches S3's ETag for empty, one-part and two-part uploads", %{tmp_dir: dir} do
      md5 = &:crypto.hash(:md5, &1)
      hex = &Base.encode16(&1, case: :lower)

      empty = Path.join(dir, "empty")
      File.write!(empty, "")
      assert Assets.multipart_etag(empty) == "#{hex.(md5.(md5.("")))}-1"

      small = Path.join(dir, "small")
      File.write!(small, "hello")
      assert Assets.multipart_etag(small) == "#{hex.(md5.(md5.("hello")))}-1"

      part = 5 * 1024 * 1024
      big = Path.join(dir, "big")
      File.write!(big, [String.duplicate("a", part), "tail"])

      assert Assets.multipart_etag(big) ==
               "#{hex.(md5.([md5.(String.duplicate("a", part)), md5.("tail")]))}-2"
    end
  end

  defp build_upload(path, content_type \\ "image/png") do
    %Plug.Upload{path: path, filename: Path.basename(path), content_type: content_type}
  end

  defp bucket, do: :cadet |> Application.fetch_env!(:uploader) |> Keyword.get(:assets_bucket)

  defp prefix(course_id), do: "#{Assets.assets_prefix()}#{course_id}/"
end
