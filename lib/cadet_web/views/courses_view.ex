defmodule CadetWeb.CoursesView do
  use CadetWeb, :view

  def render("config.json", assigns = %{config: config}) do
    show_llm_costs = match?(%{role: role} when role in [:staff, :admin], assigns[:course_reg])

    %{
      config:
        transform_map_for_view(config, %{
          courseName: :course_name,
          courseShortName: :course_short_name,
          viewable: :viewable,
          enableGame: :enable_game,
          enableAchievements: :enable_achievements,
          enableOverallLeaderboard: :enable_overall_leaderboard,
          enableContestLeaderboard: :enable_contest_leaderboard,
          topLeaderboardDisplay: :top_leaderboard_display,
          topContestLeaderboardDisplay: :top_contest_leaderboard_display,
          enableStories: :enable_stories,
          enableLlmGrading: :enable_llm_grading,
          hasLlmContent: :has_llm_content,
          enablePixelbot: :enable_pixelbot,
          llmModel: :llm_model,
          llmApiUrl: :llm_api_url,
          llmInputCost: &if(show_llm_costs, do: decimal_to_float(&1.llm_input_cost)),
          llmOutputCost: &if(show_llm_costs, do: decimal_to_float(&1.llm_output_cost)),
          llmCourseLevelPrompt: :llm_course_level_prompt,
          pixelbotRoutingPrompt: :pixelbot_routing_prompt,
          pixelbotAnswerPrompt: :pixelbot_answer_prompt,
          feedbackUrl: :feedback_url,
          sourceChapter: :source_chapter,
          sourceVariant: :source_variant,
          moduleHelpText: :module_help_text,
          languageConfig: :language_config,
          assessmentTypes: :assessment_configs,
          assetsPrefix: :assets_prefix
        })
    }
  end

  defp decimal_to_float(nil), do: nil
  defp decimal_to_float(value = %Decimal{}), do: Decimal.to_float(value)
end
