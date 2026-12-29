defmodule CadetWeb.Plug.EnsureExamAccess do
  @moduledoc """
  Restricts authenticated exam students to permitted operations in their exam course.
  """
  import Plug.Conn

  alias Cadet.Accounts.User
  alias Cadet.ExamMode

  alias CadetWeb.{
    AnswerController,
    AssessmentsController,
    AuthController,
    CoursesController,
    NotificationsController,
    TeamController,
    UserController,
    VersionsController
  }

  @operations %{
    {UserController, :index} => :status,
    {UserController, :get_latest_viewed} => :status,
    {UserController, :update_latest_viewed} => :course_selection,
    {CoursesController, :index} => :configuration,
    {CoursesController, :try_unpause_user} => :resume,
    {UserController, :pause_user} => :audit,
    {UserController, :log_user_focus_change} => :audit,
    {AssessmentsController, :index} => :assessment,
    {AssessmentsController, :show} => :assessment,
    {AssessmentsController, :unlock} => :assessment,
    {AssessmentsController, :submit} => :assessment,
    {AnswerController, :submit} => :assessment,
    {AnswerController, :check_last_modified} => :assessment,
    {VersionsController, :index} => :assessment,
    {VersionsController, :show} => :assessment,
    {VersionsController, :save} => :assessment,
    {VersionsController, :name} => :assessment,
    {TeamController, :index} => :assessment,
    {NotificationsController, :index} => :metadata,
    {NotificationsController, :acknowledge} => :metadata,
    {UserController, :update_research_agreement} => :metadata
  }

  def init(opts), do: opts

  def call(conn = %{assigns: %{current_user: %User{} = user}}, _opts) do
    %{plug: controller, plug_opts: action} =
      Phoenix.Router.route_info(
        conn.private.phoenix_router,
        conn.method,
        conn.request_path,
        conn.host
      )

    if controller == AuthController and action in [:create, :refresh, :logout] do
      conn
    else
      operation = Map.get(@operations, {controller, action}, :restricted)

      course_id =
        if operation == :course_selection,
          do: conn.body_params["courseId"],
          else: conn.path_params["course_id"]

      case ExamMode.authorize_access(user, operation, course_id) do
        :ok -> conn
        {:error, {status, message}} -> conn |> send_resp(status, message) |> halt()
      end
    end
  end

  def call(conn, _opts), do: conn
end
