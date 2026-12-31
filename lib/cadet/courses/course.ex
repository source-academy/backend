defmodule Cadet.Courses.Course do
  @moduledoc """
  The Course entity stores the configuration of a particular course.
  """
  use Cadet, :model

  alias Cadet.Courses.{AssessmentConfig, LanguageConfig}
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
          enable_llm_grading: boolean(),
          enable_pixelbot: boolean(),
          llm_api_key: String.t() | nil,
          llm_model: String.t() | nil,
          llm_api_url: String.t() | nil,
          llm_input_cost: Decimal.t() | nil,
          llm_output_cost: Decimal.t() | nil,
          llm_course_level_prompt: String.t() | nil,
          pixelbot_routing_prompt: String.t() | nil,
          pixelbot_answer_prompt: String.t() | nil,
          feedback_url: String.t() | nil,
          source_chapter: integer(),
          source_variant: String.t(),
          module_help_text: String.t(),
          language_config: map() | nil,
          assets_prefix: String.t() | nil,
          has_llm_content: boolean(),
          assessment_configs: [String.t()]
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
    field(:enable_llm_grading, :boolean, default: false)
    field(:enable_pixelbot, :boolean, default: false)
    field(:llm_api_key, :string, default: nil)
    field(:llm_model, :string, default: nil)
    field(:llm_api_url, :string, default: nil)
    field(:llm_input_cost, :decimal, default: nil)
    field(:llm_output_cost, :decimal, default: nil)
    field(:llm_course_level_prompt, :string, default: nil)
    field(:pixelbot_routing_prompt, :string, default: nil)
    field(:pixelbot_answer_prompt, :string, default: nil)
    field(:feedback_url, :string, default: nil)
    field(:source_chapter, :integer)
    field(:source_variant, :string)
    field(:module_help_text, :string)
    field(:language_config, :map)

    # for now, only settable from database
    field(:assets_prefix, :string, default: nil)

    # Virtual field computed at runtime based on assessments in course
    field(:has_llm_content, :boolean, virtual: true, default: false)

    # Virtual field populated at runtime by get_course_config/1
    field(:assessment_configs, {:array, :string}, virtual: true, default: [])

    has_many(:assessment_config, AssessmentConfig)

    timestamps()
  end

  @required_fields ~w(course_name viewable enable_game
    enable_achievements enable_overall_leaderboard enable_contest_leaderboard top_leaderboard_display top_contest_leaderboard_display enable_stories source_chapter source_variant)a
  @optional_fields ~w(course_short_name module_help_text enable_llm_grading enable_pixelbot llm_api_key llm_model llm_api_url llm_input_cost llm_output_cost llm_course_level_prompt pixelbot_routing_prompt pixelbot_answer_prompt feedback_url language_config)a

  def changeset(course, params) do
    course
    |> cast(params, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> validate_number(:llm_input_cost, greater_than_or_equal_to: 0)
    |> validate_number(:llm_output_cost, greater_than_or_equal_to: 0)
    |> validate_sublanguage_combination(params)
    |> validate_language_config()
    |> put_encrypted_llm_api_key()
  end

  defp validate_language_config(changeset) do
    validate_change(changeset, :language_config, fn :language_config, config ->
      case LanguageConfig.validate(config) do
        :ok -> []
        {:error, reason} -> [language_config: reason]
      end
    end)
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
