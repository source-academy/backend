defmodule CadetWeb.AdminPixelbotDocumentsController do
  use CadetWeb, :controller
  use PhoenixSwagger
  require Logger

  alias Cadet.Chatbot.{CourseDocuments, DocumentUploader, MetadataGenerator}
  alias Cadet.Repo

  # ---- Categories -----------------------------------------------------------

  def index(conn, _params) do
    course_id = course_id(conn)

    render(conn, "index.json", %{
      categories: CourseDocuments.list_categories(course_id),
      documents: CourseDocuments.list_documents(course_id)
    })
  end

  def create_category(conn, %{"name" => name}) when is_binary(name) do
    case CourseDocuments.create_category(course_id(conn), name) do
      {:ok, category} -> render(conn, "category.json", %{category: category})
      {:error, changeset} -> respond_changeset_error(conn, changeset)
    end
  end

  def create_category(conn, _params) do
    send_resp(conn, :bad_request, "Missing category name")
  end

  def rename_category(conn, %{"category_id" => category_id, "name" => name})
      when is_ecto_id(category_id) and is_binary(name) do
    case CourseDocuments.rename_category(course_id(conn), category_id, name) do
      {:ok, category} -> render(conn, "category.json", %{category: category})
      {:error, :not_found} -> send_resp(conn, :not_found, "Category not found")
      {:error, changeset} -> respond_changeset_error(conn, changeset)
    end
  end

  def delete_category(conn, %{"category_id" => category_id}) when is_ecto_id(category_id) do
    case CourseDocuments.delete_category(course_id(conn), category_id) do
      {:ok, _} -> send_resp(conn, :no_content, "")
      {:error, :not_found} -> send_resp(conn, :not_found, "Category not found")
      {:error, {:bad_request, message}} -> send_resp(conn, :bad_request, message)
    end
  end

  @doc """
  Uploads files to S3 and extracts metadata for the admin to review. No document rows are created
  here, so no category is involved: the admin picks one per file and save/2 persists it.
  """
  def upload(conn, %{"files" => files}) do
    case validate_uploads(files) do
      {:ok, uploads} -> process_uploads(conn, uploads)
      {:error, message} -> send_resp(conn, :bad_request, message)
    end
  end

  def upload(conn, _params) do
    send_resp(conn, :bad_request, "Missing files")
  end

  defp process_uploads(conn, uploads) do
    course = conn.assigns.course_reg.course

    {entries, _claimed} =
      Enum.reduce(uploads, {[], MapSet.new()}, fn %Plug.Upload{} = upload, {acc, claimed} ->
        course_id = course.id

        case DocumentUploader.upload(upload.filename, upload.path, course_id, claimed) do
          {:ok, %{s3_key: s3_key, media_type: media_type}} ->
            metadata = generate_metadata(upload, s3_key, media_type, course)

            entry = %{
              status: "ready",
              s3Key: s3_key,
              filename: upload.filename,
              mediaType: media_type,
              title: metadata.title,
              description: metadata.description,
              # The LLM can't know this; the admin fills it in before saving.
              releaseDate: nil
            }

            {[entry | acc], MapSet.put(claimed, s3_key)}

          {:error, {:bad_request, message}} ->
            Logger.warning("Pixelbot upload failed for #{upload.filename}: #{message}")

            entry = %{
              status: "error",
              filename: upload.filename,
              error: message
            }

            {[entry | acc], claimed}
        end
      end)

    json(conn, %{entries: Enum.reverse(entries)})
  end

  # Each rejection says what was actually wrong. Folding them all into "Missing files" told an
  # admin whose files were plainly attached to go and attach them, which sends them looking in the
  # wrong place; an unreadable part and an empty selection need different things done about them.
  defp validate_uploads(files) do
    uploads = List.wrap(files)

    cond do
      uploads == [] ->
        {:error, "No files were selected for upload"}

      Enum.all?(uploads, &match?(%Plug.Upload{}, &1)) ->
        {:ok, uploads}

      true ->
        {:error,
         "One of the uploaded parts is not a file. Accepted file types are " <>
           "#{DocumentUploader.accepted_types_sentence()}."}
    end
  end

  @doc """
  Bulk-saves new entries from upload/2 plus edits to existing ones. Every s3Key is re-validated
  against this course's prefix so an admin can't graft another course's object onto their map.
  """
  def save(conn, %{"entries" => entries}) when is_list(entries) do
    course_id = course_id(conn)
    entries = Enum.map(entries, &normalize_save_entry/1)

    {new_entries, existing_entries} = Enum.split_with(entries, &is_nil(&1[:id]))

    with :ok <- validate_s3_keys(new_entries, course_id),
         {:ok, _inserted} <- save_entries(course_id, new_entries, existing_entries) do
      render(conn, "index.json", %{
        categories: CourseDocuments.list_categories(course_id),
        documents: CourseDocuments.list_documents(course_id)
      })
    else
      {:error, {:bad_request, message}} -> send_resp(conn, :bad_request, message)
      {:error, changeset} -> respond_changeset_error(conn, changeset)
    end
  end

  def save(conn, _params) do
    send_resp(conn, :bad_request, "Missing entries")
  end

  defp save_entries(course_id, new_entries, existing_entries) do
    Repo.transaction(fn ->
      with {:ok, inserted} <- CourseDocuments.create_documents(course_id, new_entries),
           :ok <- update_existing(course_id, existing_entries) do
        inserted
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  def rename(conn, %{"document_id" => document_id, "filename" => filename})
      when is_ecto_id(document_id) and is_binary(filename) do
    case CourseDocuments.rename_document(course_id(conn), document_id, filename) do
      {:ok, document} -> render(conn, "document.json", %{document: document})
      {:error, :not_found} -> send_resp(conn, :not_found, "Document not found")
      {:error, {:bad_request, message}} -> send_resp(conn, :bad_request, message)
      {:error, changeset} -> respond_changeset_error(conn, changeset)
    end
  end

  def delete(conn, %{"document_id" => document_id}) when is_ecto_id(document_id) do
    case CourseDocuments.delete_document(course_id(conn), document_id) do
      {:ok, _} -> send_resp(conn, :no_content, "")
      {:error, :not_found} -> send_resp(conn, :not_found, "Document not found")
      {:error, changeset} -> respond_changeset_error(conn, changeset)
    end
  end

  def preview_map(conn, _params) do
    json(conn, %{documentMap: CourseDocuments.build_document_map_json(course_id(conn))})
  end

  defp course_id(conn), do: conn.assigns.course_reg.course_id

  defp generate_metadata(upload, _s3_key, media_type, course) do
    case File.read(upload.path) do
      {:ok, binary} ->
        base64 = Base.encode64(binary)
        model = course.llm_model || "gpt-4o"
        MetadataGenerator.generate(upload.filename, base64, media_type, model)

      {:error, reason} ->
        Logger.warning("Could not read #{upload.filename} for metadata: #{inspect(reason)}")
        %{title: Path.rootname(upload.filename), description: ""}
    end
  end

  @save_entry_keys %{
    "id" => :id,
    "categoryId" => :category_id,
    "title" => :title,
    "description" => :description,
    "releaseDate" => :release_date,
    "s3Key" => :s3_key,
    "filename" => :filename,
    "mediaType" => :media_type
  }

  defp normalize_save_entry(entry) do
    Enum.reduce(@save_entry_keys, %{}, fn {camel_key, atom_key}, acc ->
      case Map.fetch(entry, camel_key) do
        {:ok, value} -> Map.put(acc, atom_key, value)
        :error -> acc
      end
    end)
  end

  defp validate_s3_keys(entries, course_id) do
    prefix = "course-#{course_id}/"

    invalid =
      Enum.find(entries, fn entry ->
        s3_key = entry[:s3_key]
        is_nil(s3_key) or not String.starts_with?(s3_key, prefix)
      end)

    if invalid do
      {:error, {:bad_request, "Invalid document reference"}}
    else
      :ok
    end
  end

  defp update_existing(course_id, entries) do
    Enum.reduce_while(entries, :ok, fn entry, :ok ->
      params = Map.take(entry, [:category_id, :title, :description, :release_date])

      case CourseDocuments.update_document(course_id, entry[:id], params) do
        {:ok, _} -> {:cont, :ok}
        {:error, :not_found} -> {:halt, {:error, {:bad_request, "Document not found"}}}
        {:error, {:bad_request, message}} -> {:halt, {:error, {:bad_request, message}}}
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
  end

  defp respond_changeset_error(conn, changeset) do
    conn
    |> put_status(:bad_request)
    |> json(%{errors: translate_changeset_errors(changeset)})
  end

  defp translate_changeset_errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, _opts} -> msg end)
  end

  swagger_path :index do
    get("/courses/{course_id}/admin/pixelbot_documents")

    summary("Get the categories and documents of the course")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
    end

    response(200, "OK", Schema.ref(:PixelDocuments))
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :upload do
    post("/courses/{course_id}/admin/pixelbot_documents/upload")

    summary("Upload files and suggest their metadata; nothing is saved")

    security([%{JWT: []}])

    consumes("multipart/form-data")
    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      files(:formData, :file, "The files to upload", required: true)
    end

    response(200, "OK", Schema.ref(:PixelUpload))
    response(400, "Missing or invalid parameter(s)")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :save do
    put("/courses/{course_id}/admin/pixelbot_documents")

    summary("Create new documents and update existing ones")

    security([%{JWT: []}])

    consumes("application/json")
    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)

      body(
        :body,
        Schema.new do
          properties do
            entries(:array, "Documents; those without an id are created",
              required: true,
              items: %{type: :object}
            )
          end
        end,
        "Request body",
        required: true
      )
    end

    response(200, "OK", Schema.ref(:PixelDocuments))
    response(400, "Missing or invalid parameter(s)")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :rename do
    put("/courses/{course_id}/admin/pixelbot_documents/{document_id}/rename")

    summary("Rename a document")

    security([%{JWT: []}])

    consumes("application/json")
    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      document_id(:path, :integer, "Document ID", required: true)

      body(
        :body,
        Schema.new do
          properties do
            filename(:string, "New file name", required: true)
          end
        end,
        "Request body",
        required: true
      )
    end

    response(200, "OK", Schema.ref(:PixelDocument))
    response(400, "Missing or invalid parameter(s)")
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(404, "Document not found")
  end

  swagger_path :delete do
    PhoenixSwagger.Path.delete("/courses/{course_id}/admin/pixelbot_documents/{document_id}")

    summary("Delete a document")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      document_id(:path, :integer, "Document ID", required: true)
    end

    response(204, "Success")
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(404, "Document not found")
  end

  swagger_path :preview_map do
    get("/courses/{course_id}/admin/pixelbot_documents/map_preview")

    summary("Preview the map of the released documents")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
    end

    response(200, "OK", Schema.ref(:PixelDocumentMap))
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :create_category do
    post("/courses/{course_id}/admin/pixelbot_categories")

    summary("Create a category")

    security([%{JWT: []}])

    consumes("application/json")
    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)

      body(
        :body,
        Schema.new do
          properties do
            name(:string, "Name of the category", required: true)
          end
        end,
        "Request body",
        required: true
      )
    end

    response(200, "OK", Schema.ref(:PixelCategory))
    response(400, "Missing or invalid parameter(s)")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :rename_category do
    put("/courses/{course_id}/admin/pixelbot_categories/{category_id}")

    summary("Rename a category")

    security([%{JWT: []}])

    consumes("application/json")
    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      category_id(:path, :integer, "Category ID", required: true)

      body(
        :body,
        Schema.new do
          properties do
            name(:string, "Name of the category", required: true)
          end
        end,
        "Request body",
        required: true
      )
    end

    response(200, "OK", Schema.ref(:PixelCategory))
    response(400, "Missing or invalid parameter(s)")
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(404, "Category not found")
  end

  swagger_path :delete_category do
    PhoenixSwagger.Path.delete("/courses/{course_id}/admin/pixelbot_categories/{category_id}")

    summary("Delete a category")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      category_id(:path, :integer, "Category ID", required: true)
    end

    response(204, "Success")
    response(400, "Missing or invalid parameter(s)")
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(404, "Category not found")
  end

  def swagger_definitions do
    %{
      PixelDocuments:
        swagger_schema do
          properties do
            categories(Schema.array(:PixelCategory), "Categories", required: true)
            documents(Schema.array(:PixelDocument), "Documents", required: true)
          end
        end,
      PixelCategory:
        swagger_schema do
          properties do
            id(:integer, "ID", required: true)
            name(:string, "Name", required: true)
          end
        end,
      PixelDocument:
        swagger_schema do
          properties do
            id(:integer, "ID", required: true)
            categoryId(:integer, "Category ID")
            docKey(:string, "Key of the document")
            title(:string, "Title")
            description(:string, "Description")
            releaseDate(:string, "Release date", format: "date")
            filename(:string, "File name")
            mediaType(:string, "Media type")
          end
        end,
      PixelDocumentMap:
        swagger_schema do
          properties do
            documentMap(
              %PhoenixSwagger.Schema{description: "The released documents, as given to Pixel"},
              "",
              required: true
            )
          end
        end,
      PixelUpload:
        swagger_schema do
          properties do
            entries(:array, "One entry per file, with its suggested metadata or its error",
              required: true,
              items: %{type: :object}
            )
          end
        end
    }
  end
end
