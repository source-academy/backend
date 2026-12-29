defmodule Cadet.Courses.Course do
  @moduledoc """
  The Course entity stores the configuration of a particular course.
  """
  use Cadet, :model

  alias Cadet.Courses.AssessmentConfig
  alias CadetWeb.AICommentsHelpers

  @type t :: %__MODULE__{
          course_name: String.t(),
          course_short_name: String.t(),
          viewable: boolean(),
          enable_game: boolean(),
          enable_achievements: boolean(),
          enable_overall_leaderboard: boolean(),
          enable_contest_leaderboard: boolean(),
          top_leaderboard_display: integer(),
          top_contest_leaderboard_display: integer(),
          enable_stories: boolean(),
          enable_exam_mode: boolean(),
          resume_code: String.t(),
          is_official_course: boolean(),
          enable_llm_grading: boolean(),
          enable_pixelbot: boolean(),
          llm_api_key: String.t() | nil,
          llm_model: String.t() | nil,
          llm_api_url: String.t() | nil,
          llm_course_level_prompt: String.t() | nil,
          pixelbot_routing_prompt: String.t() | nil,
          pixelbot_answer_prompt: String.t() | nil,
          feedback_url: String.t() | nil,
          source_chapter: integer(),
          source_variant: String.t(),
          module_help_text: String.t(),
          assets_prefix: String.t() | nil
        }

  schema "courses" do
    field(:course_name, :string)
    field(:course_short_name, :string)
    field(:viewable, :boolean, default: true)
    field(:enable_game, :boolean, default: true)
    field(:enable_achievements, :boolean, default: true)
    field(:enable_overall_leaderboard, :boolean, default: true)
    field(:enable_contest_leaderboard, :boolean, default: true)
    field(:top_leaderboard_display, :integer, default: 100)
    field(:top_contest_leaderboard_display, :integer, default: 10)
    field(:enable_stories, :boolean, default: false)
    field(:enable_exam_mode, :boolean, default: false)
    field(:resume_code, :string)
    field(:is_official_course, :boolean, default: false)
    field(:enable_llm_grading, :boolean, default: false)
    field(:enable_pixelbot, :boolean, default: false)
    field(:llm_api_key, :string, default: nil)
    field(:llm_model, :string, default: nil)
    field(:llm_api_url, :string, default: nil)
    field(:llm_course_level_prompt, :string, default: nil)
    field(:pixelbot_routing_prompt, :string, default: nil)
    field(:pixelbot_answer_prompt, :string, default: nil)
    field(:feedback_url, :string, default: nil)
    field(:source_chapter, :integer)
    field(:source_variant, :string)
    field(:module_help_text, :string)

    # for now, only settable from database
    field(:assets_prefix, :string, default: nil)

    has_many(:assessment_config, AssessmentConfig)

    timestamps()
  end

  @required_fields ~w(course_name viewable enable_game
    enable_exam_mode enable_achievements enable_overall_leaderboard enable_contest_leaderboard top_leaderboard_display top_contest_leaderboard_display enable_stories source_chapter source_variant)a
  @optional_fields ~w(course_short_name module_help_text resume_code enable_llm_grading enable_pixelbot llm_api_key llm_model llm_api_url llm_course_level_prompt pixelbot_routing_prompt pixelbot_answer_prompt feedback_url)a

  def changeset(course, params) do
    course
    |> cast(params, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> validate_sublanguage_combination(params)
    |> validate_resume_code()
    |> validate_exam_mode()
    |> put_encrypted_llm_api_key()
  end

  defp validate_resume_code(changeset) do
    if Map.has_key?(changeset.params || %{}, "resume_code") do
      changeset
      |> validate_required([:resume_code], message: "Resume code must not be empty.")
      |> validate_length(:resume_code, min: 4)
    else
      changeset
    end
  end

  defp validate_exam_mode(changeset) do
    if get_field(changeset, :enable_exam_mode) == true and
         get_field(changeset, :is_official_course) != true do
      add_error(
        changeset,
        :enable_exam_mode,
        "Exam mode is only available for official institution course."
      )
    else
      changeset
    end
  end

  def put_encrypted_llm_api_key(changeset) do
    if llm_api_key = get_change(changeset, :llm_api_key) do
      if is_binary(llm_api_key) and llm_api_key != "" do
        encrypted = AICommentsHelpers.encrypt_llm_api_key(llm_api_key)

        case encrypted do
          {:error, :invalid_encryption_key} ->
            add_error(
              changeset,
              :llm_api_key,
              "encryption key is not configured properly, cannot store LLM API key"
            )

          encrypted ->
            put_change(changeset, :llm_api_key, encrypted)
        end
      else
        # If empty string or nil is provided, don't encrypt but don't add error
        changeset
      end
    else
      changeset
    end
  end

  # Chapters above 4 are positions in the language directory; the bound is the same as for libraries.
  @max_source_chapter 20

  # Validates combination of Source chapter and variant
  defp validate_sublanguage_combination(changeset, params) do
    chap = Map.has_key?(params, :source_chapter)
    var = Map.has_key?(params, :source_variant)

    # not (chap xor var)
    case {chap, var} do
      {true, true} ->
        case get_field(changeset, :source_chapter) do
          1 ->
            validate_inclusion(changeset, :source_variant, [
              "default",
              "lazy",
              "wasm",
              "native",
              "typed"
            ])

          2 ->
            validate_inclusion(changeset, :source_variant, ["default", "lazy", "native", "typed"])

          3 ->
            validate_inclusion(changeset, :source_variant, [
              "default",
              "concurrent",
              "non-det",
              "native",
              "typed"
            ])

          4 ->
            validate_inclusion(changeset, :source_variant, ["default", "gpu", "native"])

          # With Conductor, the frontend saves the 1-based position of a language in the language
          # directory (python4Typed is 5, and so on) with the variant "default".
          chapter when is_integer(chapter) and chapter in 5..@max_source_chapter ->
            validate_inclusion(changeset, :source_variant, ["default"])

          _ ->
            add_error(changeset, :source_chapter, "is invalid")
        end

      {false, false} ->
        changeset

      {_, _} ->
        add_error(
          changeset,
          :source_chapter,
          "source chapter and source variant must be present together"
        )
    end
  end
end
