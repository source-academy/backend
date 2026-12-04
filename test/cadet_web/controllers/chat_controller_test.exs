defmodule CadetWeb.ChatControllerTest do
  alias CadetWeb.ChatController
  use CadetWeb.ConnCase
  use ExVCR.Mock, adapter: Cadet.Test.ExVCRHackney

  import Mock

  @moduletag :serial

  setup_all do
    # This essentially does :application.ensure_all_started(:hackney)
    HTTPoison.start()
  end

  setup context do
    if context[:requires_setup] do
      conversation = insert(:conversation)
      {:ok, conversation_id: conversation.id}
    else
      {:ok, conversation_id: nil}
    end
  end

  test "swagger" do
    ChatController.swagger_path_chat("json")
  end

  describe "POST /chats" do
    test "unauthenticated request", %{conn: conn} do
      conn =
        post(conn, "/v2/chats", %{"json" => [%{"role" => "assistant", "content" => "Hello"}]})

      assert response(conn, :unauthorized) == "Unauthorised"
    end

    @tag authenticate: :student
    test "authenticated request initializes chat", %{conn: conn} do
      conn = post(conn, "/v2/chats", %{})

      assert %{
               "conversationId" => _,
               "messages" => _,
               "maxContentSize" => _
             } = json_response(conn, 200)
    end
  end

  describe "POST /chats/message" do
    @tag authenticate: :student
    @tag requires_setup: true
    test "Conversation belongs to another user", %{conn: conn, conversation_id: conversation_id} do
      assert conversation_id != nil

      use_cassette "chatbot/chat_conversation#1", custom: true do
        conn =
          post(conn, "/v2/chats/message", %{
            "message" => "How to implement recursion in JavaScript?",
            "section" => "SICP-1",
            "initialContext" => "Recursion is a fundamental concept in computer science."
          })

        assert response(conn, :not_found) == "Conversation not found"
      end
    end

    @tag authenticate: :student
    test "Conversation belongs to own user", %{conn: conn} do
      use_cassette "chatbot/chat_conversation#1", custom: true do
        conversation = insert(:conversation, user: conn.assigns.current_user, prepend_context: [])

        conn =
          post(conn, "/v2/chats/message", %{
            "message" => "How to implement recursion in JavaScript?",
            "section" => "SICP-1",
            "initialContext" => "Recursion is a fundamental concept in computer science."
          })

        assert json_response(conn, 200) == %{
                 "conversationId" => conversation.id,
                 "response" => "Some hardcoded test response."
               }
      end
    end

    @tag authenticate: :student
    @tag requires_setup: true
    test "The content length is too long",
         %{conn: conn, conversation_id: conversation_id} do
      assert conversation_id != nil
      max_message_length = ChatController.max_content_length()
      message_exceed_length = String.duplicate("a", max_message_length + 1)

      conn =
        post(conn, "/v2/chats/message", %{
          "conversation_id" => conversation_id,
          "message" => "#{message_exceed_length}",
          "section" => "SICP-1",
          "initialContext" => "Recursion is a fundamental concept in computer science."
        })

      assert response(conn, :unprocessable_entity) ==
               "Message exceeds the maximum allowed length of #{max_message_length}"
    end

    @tag authenticate: :student
    test "no conversation for user with max-length message", %{conn: conn} do
      max_message_length = ChatController.max_content_length()
      message_exceed_length = String.duplicate("a", max_message_length)

      conn =
        post(conn, "/v2/chats/message", %{
          "message" => "#{message_exceed_length}",
          "section" => "SICP-1",
          "initialContext" => "Recursion is a fundamental concept in computer science."
        })

      assert response(conn, :not_found) == "Conversation not found"
    end

    @tag authenticate: :student
    test "OpenAI error returns 500", %{conn: conn} do
      use_cassette "chatbot/chat_openai_error#1", custom: true do
        insert(:conversation, user: conn.assigns.current_user, prepend_context: [])

        conn =
          post(conn, "/v2/chats/message", %{
            "message" => "Hello",
            "section" => "SICP-1",
            "initialContext" => "Some context."
          })

        assert response(conn, 500) =~ "Internal server error"
      end
    end

    @tag authenticate: :student
    test "OpenAI empty choices returns 500", %{conn: conn} do
      use_cassette "chatbot/chat_empty_choices#1", custom: true do
        insert(:conversation, user: conn.assigns.current_user, prepend_context: [])

        conn =
          post(conn, "/v2/chats/message", %{
            "message" => "Hello",
            "section" => "SICP-1",
            "initialContext" => "Some context."
          })

        assert response(conn, 500) == "No response from AI"
      end
    end

    # An HTTP-level failure (a timeout, a closed socket) surfaces as a bare atom rather than the
    # error map the API returns, and get_in/2 on one would raise — turning a handled 500 into an
    # unhandled crash.
    @tag authenticate: :student
    test "a non-map OpenAI error still returns a 500 with a readable message", %{conn: conn} do
      insert(:conversation, user: conn.assigns.current_user, prepend_context: [])

      with_mock OpenAI, [:passthrough], chat_completion: fn _opts -> {:error, :timeout} end do
        conn =
          post(conn, "/v2/chats/message", %{
            "message" => "Hello",
            "section" => "SICP-1",
            "initialContext" => "Some context."
          })

        assert response(conn, 500) == "Unknown OpenAI error"
      end
    end

    @tag authenticate: :student
    test "missing parameters", %{conn: conn} do
      conn =
        post(conn, "/v2/chats/message", %{
          "message" => "How to implement recursion in JavaScript?",
          "section" => "SICP-1"
        })

      assert response(conn, :bad_request) == "Missing or invalid parameter(s)"
    end

    @tag authenticate: :student
    test "nil initialContext", %{conn: conn} do
      conn =
        post(conn, "/v2/chats/message", %{
          "message" => "How to implement recursion in JavaScript?",
          "section" => "SICP-1",
          "initialContext" => nil
        })

      assert response(conn, :bad_request) == "Missing or invalid parameter(s)"
    end
  end
end
