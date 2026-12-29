defmodule Cadet.Courses.CourseTest do
  alias Cadet.Courses.Course

  use Cadet.ChangesetCase, entity: Course

  # Everything that is required, so that only the chapter and the variant decide.
  defp with_chapter(source_chapter, source_variant) do
    %{
      course_name: "Programming Methodology",
      source_chapter: source_chapter,
      source_variant: source_variant,
      top_leaderboard_display: 100,
      top_contest_leaderboard_display: 10
    }
  end

  describe "Course Configuration Changesets" do
    test "unofficial courses reject exam mode regardless of parameter representation" do
      course = build(:course, is_official_course: false)

      for enabled <- [true, "true"],
          params <- [%{enable_exam_mode: enabled}, %{"enable_exam_mode" => enabled}] do
        changeset = Course.changeset(course, params)

        refute changeset.valid?
        assert Keyword.has_key?(changeset.errors, :enable_exam_mode)
      end
    end

    test "official courses accept cast exam settings with atom or string keys" do
      course = build(:course, is_official_course: true)

      for enabled <- [true, "true"],
          params <- [%{enable_exam_mode: enabled}, %{"enable_exam_mode" => enabled}] do
        changeset = Course.changeset(course, params)
        assert changeset.valid?
        assert get_field(changeset, :enable_exam_mode) == true
      end
    end

    test "official courses can disable exam mode" do
      course = build(:course, is_official_course: true, enable_exam_mode: true)

      for disabled <- [false, "false"] do
        changeset =
          Course.changeset(course, %{course_name: "Renamed", enable_exam_mode: disabled})

        assert changeset.valid?
        assert get_field(changeset, :enable_exam_mode) == false
      end
    end

    test "invalid resume code replacements return changeset errors" do
      course = build(:course)

      for code <- [nil, 1234, true, [], %{}, "", "   ", "a", "ab", "abc", "😀😀"],
          params <- [%{resume_code: code}, %{"resume_code" => code}] do
        changeset = Course.changeset(course, params)

        refute changeset.valid?
        assert Keyword.has_key?(changeset.errors, :resume_code)
      end
    end

    test "resume codes accept four or more characters without requiring digits" do
      course = build(:course)

      for code <- ["0123", "abcd", "a1b2", "longer-code", "😀😀😀😀"],
          params <- [%{resume_code: code}, %{"resume_code" => code}] do
        changeset = Course.changeset(course, params)

        assert changeset.valid?
        assert get_field(changeset, :resume_code) == code
      end
    end

    test "omitted resume codes are preserved and valid text is stored unchanged" do
      course = build(:course, resume_code: "keep-me")

      for params <- [%{course_name: "Renamed"}, %{"course_name" => "Renamed"}] do
        changeset = Course.changeset(course, params)
        assert changeset.valid?
        assert get_field(changeset, :resume_code) == "keep-me"
      end

      for params <- [%{resume_code: "  spanning_tree  "}, %{"resume_code" => "  spanning_tree  "}] do
        changeset = Course.changeset(course, params)
        assert changeset.valid?
        assert get_field(changeset, :resume_code) == "  spanning_tree  "
      end
    end

    test "exam settings coexist with language directory positions and encrypted LLM keys" do
      course = struct(Course, Map.put(with_chapter(5, "default"), :is_official_course, true))

      changeset =
        Course.changeset(course, %{
          enable_exam_mode: true,
          resume_code: "exam-resume",
          enable_llm_grading: true,
          enable_pixelbot: true,
          llm_api_key: "test-api-key"
        })

      assert changeset.valid?
      updated = Ecto.Changeset.apply_changes(changeset)
      assert updated.enable_exam_mode == true
      assert updated.enable_llm_grading == true
      assert updated.enable_pixelbot == true
      assert updated.source_chapter == 5
      refute updated.llm_api_key == "test-api-key"

      assert CadetWeb.AICommentsHelpers.decrypt_llm_api_key(updated.llm_api_key) ==
               {:ok, "test-api-key"}
    end

    test "an otherwise valid unofficial course cannot enable exam mode" do
      changeset =
        %Course{}
        |> Course.changeset(Map.put(with_chapter(5, "default"), :enable_exam_mode, true))

      assert {"Exam mode is only available for official institution course.", []} ==
               changeset.errors[:enable_exam_mode]
    end

    test "valid changesets" do
      assert_changeset(
        %{
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          course_short_name: "CS2040S",
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          viewable: false,
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          enable_game: false,
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          enable_achievements: false,
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          module_help_text: "",
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          module_help_text: "Module help text",
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          enable_game: true,
          enable_achievements: true,
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          enable_game: true,
          enable_achievements: true,
          enable_stories: false,
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          source_chapter: 1,
          source_variant: "wasm",
          course_name: "Data Structures and Algorithms",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          source_chapter: 2,
          source_variant: "lazy",
          course_name: "Data Structures and Algorithms",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          source_chapter: 3,
          source_variant: "non-det",
          course_name: "Data Structures and Algorithms",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          source_chapter: 3,
          source_variant: "native",
          course_name: "Data Structures and Algorithms",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          source_chapter: 2,
          source_variant: "typed",
          course_name: "Data Structures and Algorithms",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          source_chapter: 4,
          source_variant: "default",
          enable_achievements: true,
          course_name: "Data Structures and Algorithms",
          top_leaderboard_display: 100,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 200,
          top_contest_leaderboard_display: 10
        },
        :valid
      )

      assert_changeset(
        %{
          course_name: "Data Structures and Algorithms",
          source_chapter: 1,
          source_variant: "default",
          top_leaderboard_display: 350,
          top_contest_leaderboard_display: 10
        },
        :valid
      )
    end

    test "invalid changeset missing required params" do
      assert_changeset(%{source_chapter: 2}, :invalid)
      assert_changeset(%{source_variant: "default"}, :invalid)
    end

    test "valid changeset with a language directory position as chapter" do
      for chapter <- [5, 6, 20] do
        assert_changeset(with_chapter(chapter, "default"), :valid)
      end
    end

    test "invalid changeset with invalid chapter" do
      assert_changeset(with_chapter(1, "default"), :valid)
      assert_changeset(with_chapter(21, "default"), :invalid)
      assert_changeset(with_chapter(0, "default"), :invalid)
      assert_changeset(with_chapter(5, "lazy"), :invalid)
    end

    test "invalid changeset with invalid variant" do
      assert_changeset(%{source_chapter: Enum.random(1..4), source_variant: "error"}, :invalid)
    end

    test "invalid changeset with invalid chapter-variant combination" do
      assert_changeset(%{source_chapter: 4, source_variant: "lazy"}, :invalid)
    end

    test "invalid changeset with invalid exam mode and official course combination" do
      assert_changeset(%{enable_exam_mode: true, is_official_course: false}, :invalid)
    end

    test "invalid changeset with invalid course resume code" do
      assert_changeset(%{resume_code: ""}, :invalid)
    end
  end
end
