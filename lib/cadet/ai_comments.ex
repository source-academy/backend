defmodule Cadet.AIComments do
  @moduledoc """
  Handles operations related to AI comments, including creation, updates, and retrieval.
  """

  import Ecto.Query

  alias Cadet.AIComments.{AIComment, AICommentVersion}
  alias Cadet.Assessments.{Answer, Submission}
  alias Cadet.Repo

  @doc """
  Splits a raw LLM response into non-empty comment suggestions.
  """
  def split_comments(nil), do: []

  def split_comments(response) when is_binary(response) do
    response
    |> String.split("|||")
    |> Enum.filter(&(String.trim(&1) != ""))
  end

  @doc """
  Identifies the content of a generated response, so that a selection can be
  matched to the response the grader reviewed.
  """
  def response_revision(nil), do: nil

  def response_revision(response) when is_binary(response) do
    :sha256 |> :crypto.hash(response) |> Base.encode16(case: :lower)
  end

  @doc """
  Creates a new AI comment log entry.
  """
  def create_ai_comment(attrs \\ %{}) do
    %AIComment{}
    |> AIComment.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Gets an AI comment by ID.
  """
  def get_ai_comment(id) do
    case Repo.get(AIComment, id) do
      nil -> {:error, :not_found}
      comment -> {:ok, comment}
    end
  end

  @doc """
  Retrieves the latest AI comment for a specific submission and question.
  Returns `nil` if no comment exists.
  """
  def get_latest_ai_comment(answer_id) do
    answer_id |> latest_ai_comment_query() |> Repo.one()
  end

  defp lock_latest_ai_comment(answer_id) do
    answer_id |> latest_ai_comment_query() |> lock("FOR UPDATE") |> Repo.one()
  end

  defp latest_ai_comment_query(answer_id) do
    from(c in AIComment,
      where: c.answer_id == ^answer_id,
      order_by: [desc: c.inserted_at, desc: c.id],
      limit: 1
    )
  end

  @doc """
  Saves the outcome of a generation request for an answer.

  A successful outcome replaces the existing response and clears its selections
  and edits. A failed one (`attrs.error` is set) only records the error.

  `answer` must be the answer, with its submission, as loaded before the request
  was sent. Returns `{:error, :submission_changed}` if the submission has been
  unsubmitted since then.
  """
  def save_generation(answer = %Answer{submission: %Submission{}}, attrs) do
    Repo.transaction(fn ->
      with :ok <- lock_unchanged_submission(answer.submission),
           {:ok, comment} <- upsert_generation(lock_latest_ai_comment(answer.id), attrs) do
        comment
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  # Unsubmitting updates the submission row before deleting its comments, so holding this
  # lock until commit stops a pending generation from recreating them.
  defp lock_unchanged_submission(%Submission{id: id, unsubmitted_at: unsubmitted_at}) do
    query = from(s in Submission, where: s.id == ^id, lock: "FOR NO KEY UPDATE")

    case Repo.one(query) do
      %Submission{unsubmitted_at: ^unsubmitted_at} -> :ok
      _ -> {:error, :submission_changed}
    end
  end

  defp upsert_generation(nil, attrs), do: create_ai_comment(attrs)

  defp upsert_generation(comment, %{error: error}) when not is_nil(error),
    do: update_ai_comment(comment.id, %{error: error})

  defp upsert_generation(comment, attrs), do: replace_ai_comment(comment.id, attrs)

  @doc """
  Updates an existing AI comment with new attributes.
  """
  def update_ai_comment(id, attrs) do
    id
    |> get_ai_comment()
    |> case do
      {:error, :not_found} ->
        {:error, :not_found}

      {:ok, comment} ->
        comment
        |> AIComment.changeset(attrs)
        |> Repo.update()
    end
  end

  @doc """
  Replaces an existing AI comment's generated response and clears stale
  selections and edit versions atomically.
  """
  def replace_ai_comment(id, attrs) do
    reset_attrs =
      Map.merge(attrs, %{
        selected_indices: [],
        finalized_by_id: nil,
        finalized_at: nil
      })

    Repo.transaction(fn ->
      with comment when not is_nil(comment) <-
             Repo.one(from(c in AIComment, where: c.id == ^id, lock: "FOR UPDATE")),
           {:ok, updated} <- comment |> AIComment.changeset(reset_attrs) |> Repo.update() do
        Repo.delete_all(from(v in AICommentVersion, where: v.ai_comment_id == ^comment.id))
        updated
      else
        nil -> Repo.rollback(:not_found)
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Atomically saves selected comment indices and edit versions for an answer.
  """
  def save_chosen_comments(answer_id, ai_comments_params, editor_id) do
    Repo.transaction(fn ->
      case save_chosen_comments_in_tx(answer_id, ai_comments_params, editor_id) do
        {:ok, updated} -> updated
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Saves selected comment indices and edit versions within an existing transaction.
  Accepts either camelCase (`selectedIndices`) or snake_case (`selected_indices`) keys.

  If a response revision is given, it must match the current response; otherwise
  `{:error, :stale_ai_comments}` is returned.
  """
  def save_chosen_comments_in_tx(answer_id, ai_comments_params, editor_id) do
    with {:ok, selected_indices, parsed_edits} <- parse_ai_comments_params(ai_comments_params),
         ai_comment when not is_nil(ai_comment) <- lock_latest_ai_comment(answer_id),
         :ok <- check_response_revision(ai_comment, ai_comments_params),
         :ok <- check_indices(ai_comment, selected_indices, parsed_edits),
         {:ok, updated} <- update_selected_comment(ai_comment, selected_indices, editor_id),
         :ok <- persist_comment_edits_in_tx(ai_comment, selected_indices, parsed_edits, editor_id) do
      {:ok, updated}
    else
      nil -> {:error, :ai_comment_not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Creates a new version entry for a specific comment index.
  Automatically determines the next version number and skips inserting a
  duplicate version when the latest saved content is already identical.
  """
  def create_comment_version(ai_comment_id, comment_index, content, editor_id) do
    Repo.transaction(fn ->
      case create_comment_version_in_tx(ai_comment_id, comment_index, content, editor_id) do
        {:ok, version} -> version
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Gets all versions for a specific AI comment, ordered by comment_index and version_number.
  """
  def get_comment_versions(ai_comment_id) do
    Repo.all(
      from(v in AICommentVersion,
        where: v.ai_comment_id == ^ai_comment_id,
        order_by: [asc: v.comment_index, asc: v.version_number]
      )
    )
  end

  @doc """
  Gets the latest version for a specific comment index.
  """
  def get_latest_version(ai_comment_id, comment_index) do
    Repo.one(
      from(v in AICommentVersion,
        where: v.ai_comment_id == ^ai_comment_id and v.comment_index == ^comment_index,
        order_by: [desc: v.version_number],
        limit: 1
      )
    )
  end

  @doc """
  Gets a map of `comment_index => latest content` for the given indices.
  """
  def get_latest_versions(_ai_comment_id, []), do: %{}

  def get_latest_versions(ai_comment_id, comment_indices) when is_list(comment_indices) do
    query =
      from(v in AICommentVersion,
        where: v.ai_comment_id == ^ai_comment_id and v.comment_index in ^comment_indices,
        distinct: v.comment_index,
        order_by: [asc: v.comment_index, desc: v.version_number],
        select: {v.comment_index, v.content}
      )

    query
    |> Repo.all()
    |> Map.new()
  end

  defp check_response_revision(ai_comment, params) do
    revision = Map.get(params, "response_revision") || Map.get(params, "responseRevision")

    if is_nil(revision) or revision == response_revision(ai_comment.response) do
      :ok
    else
      {:error, :stale_ai_comments}
    end
  end

  defp check_indices(ai_comment, selected_indices, parsed_edits) do
    count = ai_comment.response |> split_comments() |> length()

    cond do
      Enum.any?(selected_indices, &(&1 >= count)) -> {:error, :invalid_ai_comments}
      Enum.any?(parsed_edits, fn {index, _text} -> index >= count end) -> {:error, :invalid_edits}
      true -> :ok
    end
  end

  defp update_selected_comment(ai_comment, selected_indices, finalized_by_id) do
    ai_comment
    |> AIComment.changeset(%{
      selected_indices: selected_indices,
      finalized_by_id: finalized_by_id,
      finalized_at: DateTime.truncate(DateTime.utc_now(), :second)
    })
    |> Repo.update()
  end

  defp persist_comment_edits_in_tx(ai_comment, selected_indices, parsed_edits, editor_id) do
    edits_map = Map.new(parsed_edits)
    original_comments = split_comments(ai_comment.response)
    unedited_indices = Enum.reject(selected_indices, &Map.has_key?(edits_map, &1))
    latest_by_index = get_latest_versions(ai_comment.id, unedited_indices)

    revert_entries =
      unedited_indices
      |> Enum.reduce([], fn index, acc ->
        case {Map.get(latest_by_index, index), Enum.at(original_comments, index)} do
          {latest_content, original}
          when is_binary(latest_content) and is_binary(original) and latest_content != original ->
            [{index, original} | acc]

          _ ->
            acc
        end
      end)
      |> Enum.reverse()

    Enum.reduce_while(parsed_edits ++ revert_entries, :ok, fn {index, text}, :ok ->
      case create_comment_version_in_tx(ai_comment.id, index, text, editor_id) do
        {:ok, _version} -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp create_comment_version_in_tx(ai_comment_id, comment_index, content, editor_id) do
    # Serialize version creation per (ai_comment_id, comment_index)
    # to avoid duplicate version numbers.
    case Repo.query(
           "SELECT pg_advisory_xact_lock((($1::bigint << 32) | $2::bigint)::bigint)",
           [ai_comment_id, comment_index]
         ) do
      {:ok, _} ->
        case get_latest_version(ai_comment_id, comment_index) do
          %{content: ^content} = latest ->
            {:ok, latest}

          latest ->
            next_version = if(latest, do: latest.version_number, else: 0) + 1

            %AICommentVersion{}
            |> AICommentVersion.changeset(%{
              ai_comment_id: ai_comment_id,
              comment_index: comment_index,
              version_number: next_version,
              content: content,
              editor_id: editor_id
            })
            |> Repo.insert()
        end

      {:error, error} ->
        {:error, error}
    end
  end

  defp parse_ai_comments_params(params) when is_map(params) do
    raw_indices =
      cond do
        Map.has_key?(params, "selected_indices") -> Map.get(params, "selected_indices")
        Map.has_key?(params, "selectedIndices") -> Map.get(params, "selectedIndices")
        true -> :missing
      end

    raw_edits = Map.get(params, "edits", %{})

    with {:ok, selected_indices} <- parse_selected_indices(raw_indices),
         {:ok, parsed_edits} <- parse_edits(raw_edits) do
      {:ok, selected_indices, parsed_edits}
    end
  end

  defp parse_ai_comments_params(_), do: {:error, :invalid_ai_comments}

  defp parse_selected_indices(indices) when is_list(indices) do
    if Enum.all?(indices, &(is_integer(&1) and &1 >= 0)) do
      {:ok, indices |> Enum.uniq() |> Enum.sort()}
    else
      {:error, :invalid_ai_comments}
    end
  end

  defp parse_selected_indices(_), do: {:error, :invalid_ai_comments}

  defp parse_edits(edits) when is_map(edits) do
    edits
    |> Enum.reduce_while({:ok, []}, fn {index_key, edited_text}, {:ok, acc} ->
      with {:ok, index} <- parse_edit_index(index_key),
           true <- is_binary(edited_text) and String.trim(edited_text) != "" do
        {:cont, {:ok, [{index, edited_text} | acc]}}
      else
        _ -> {:halt, {:error, :invalid_edits}}
      end
    end)
    |> case do
      {:ok, parsed_edits} -> {:ok, Enum.sort_by(parsed_edits, &elem(&1, 0))}
      {:error, :invalid_edits} -> {:error, :invalid_edits}
    end
  end

  defp parse_edits(_), do: {:error, :invalid_edits}

  defp parse_edit_index(index) when is_integer(index) and index >= 0, do: {:ok, index}

  defp parse_edit_index(index_str) when is_binary(index_str) do
    case Integer.parse(index_str) do
      {index, ""} when index >= 0 -> {:ok, index}
      _ -> {:error, :invalid_edits}
    end
  end

  defp parse_edit_index(_), do: {:error, :invalid_edits}
end
