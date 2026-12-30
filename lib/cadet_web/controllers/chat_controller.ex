defmodule CadetWeb.ChatController do
  @moduledoc """
  Handles the chatbot conversation API endpoints.
  Each user has exactly one conversation.
  """
  use CadetWeb, :controller
  use PhoenixSwagger
  require Logger

  alias Cadet.Chatbot.{Conversation, LlmConversations}
  @max_content_size 1000

  def init_chat(conn, _params) do
    user = conn.assigns.current_user
    Logger.info("Initializing chat for user #{user.id}")

    # Get existing conversation for user or create a new one (one per user)
    case LlmConversations.get_or_create_conversation(user.id) do
      {:ok, conversation} ->
        Logger.info(
          "Chat initialized successfully for user #{user.id}. Conversation ID: #{conversation.id}."
        )

        conn
        |> put_status(:ok)
        |> render("conversation_init.json", %{
          conversation_id: conversation.id,
          messages: conversation.messages,
          max_content_size: @max_content_size
        })

      {:error, error_message} ->
        Logger.error("Failed to initialize chat for user #{user.id}. Error: #{error_message}.")
        send_resp(conn, :unprocessable_entity, error_message)
    end
  end

  swagger_path :chat do
    post("/chats/message")

    summary("Send a message to the chatbot and get its reply")

    security([%{JWT: []}])

    consumes("application/json")
    produces("application/json")

    parameters do
      body(
        :body,
        Schema.new do
          properties do
            message(:string, "The message of the user", required: true)
            section(:string, "The textbook section the user is reading", required: true)
            initialContext(:string, "The text visible to the user", required: true)
          end
        end,
        "Request body",
        required: true
      )
    end

    response(200, "OK", Schema.ref(:ChatReply))
    response(400, "Missing or invalid parameter(s)")
    response(401, "Unauthorised")
    response(404, "No conversation found for user")
    response(422, "Message exceeds the maximum allowed length")
    response(500, "When the OpenAI API returns an error")
  end

  def chat(
        conn,
        %{
          "message" => user_message,
          "section" => section,
          "initialContext" => visible_text
        }
      )
      when is_binary(user_message) and is_binary(section) and is_binary(visible_text) do
    user = conn.assigns.current_user

    Logger.info(
      "Processing chat message for user #{user.id}. Message length: #{String.length(user_message)}."
    )

    # User is locked to a single conversation - fetch it by user_id only
    with true <- String.length(user_message) <= @max_content_size || {:error, :message_too_long},
         {:ok, conversation} <- LlmConversations.get_conversation_for_user(user.id),
         {:ok, updated_conversation} <-
           LlmConversations.add_message(conversation, "user", user_message),
         system_prompt <- Cadet.Chatbot.PromptBuilder.build_prompt(section, visible_text),
         payload <- generate_payload(updated_conversation, system_prompt) do
      handle_openai_call(conn, payload, updated_conversation, conversation.id)
    else
      {:error, :message_too_long} ->
        Logger.error(
          "Message too long for user #{user.id}. Length: #{String.length(user_message)}."
        )

        send_resp(
          conn,
          :unprocessable_entity,
          "Message exceeds the maximum allowed length of #{@max_content_size}"
        )

      {:error, {:not_found, error_message}} ->
        Logger.error("No conversation found for user #{user.id}. User must init_chat first.")

        send_resp(conn, :not_found, error_message)

      {:error, error_message} ->
        Logger.error("An error occurred for user #{user.id}. Error: #{error_message}.")
        send_resp(conn, 500, error_message)
    end
  end

  def chat(conn, _params) do
    Logger.error("Chat request failed due to missing parameters.")
    send_resp(conn, :bad_request, "Missing or invalid parameter(s)")
  end

  defp handle_openai_call(conn, payload, updated_conversation, conversation_id) do
    case OpenAI.chat_completion(model: "gpt-4", messages: payload) do
      {:ok, result_map} ->
        choices = Map.get(result_map, :choices, [])

        bot_message =
          case choices do
            [first | _] -> first["message"]["content"]
            _ -> nil
          end

        if is_nil(bot_message) do
          Logger.error("OpenAI returned empty choices")
          LlmConversations.add_error_message(updated_conversation)
          send_resp(conn, 500, "No response from AI")
        else
          case LlmConversations.add_message(updated_conversation, "assistant", bot_message) do
            {:ok, _} ->
              render(conn, "conversation.json", %{
                conversation_id: conversation_id,
                response: bot_message
              })

            {:error, error_message} ->
              Logger.error("Failed to save bot response: #{error_message}")
              send_resp(conn, 500, error_message)
          end
        end

      {:error, reason} ->
        error_message = openai_error_message(reason)
        Logger.error("OpenAI API error: #{error_message}")
        LlmConversations.add_error_message(updated_conversation)
        send_resp(conn, 500, error_message)
    end
  end

  defp openai_error_message(reason) when is_map(reason) do
    get_in(reason, ["error", "message"]) || "Unknown OpenAI error"
  end

  defp openai_error_message(reason) do
    Logger.error("Unexpected non-map OpenAI error: #{inspect(reason)}")
    "Unknown OpenAI error"
  end

  @context_size 10

  @spec generate_payload(Conversation.t(), String.t()) :: list(map())
  defp generate_payload(conversation, system_prompt) do
    system_context = [%{role: "system", content: system_prompt}]
    # Only get the last 10 messages into the context
    messages_payload =
      conversation.messages
      |> Enum.reverse()
      |> Enum.take(@context_size)
      |> Enum.map(&Map.take(&1, [:role, :content, "role", "content"]))
      |> Enum.reverse()

    system_context ++ messages_payload
  end

  def max_content_length, do: @max_content_size

  swagger_path :init_chat do
    post("/chats")

    summary("Get or create the conversation of the user with the chatbot")

    security([%{JWT: []}])

    produces("application/json")
    response(200, "OK", Schema.ref(:ChatConversation))
    response(401, "Unauthorised")
    response(422, "The conversation could not be created")
  end

  def swagger_definitions do
    %{
      ChatConversation:
        swagger_schema do
          properties do
            conversationId(:integer, "Conversation ID", required: true)
            messages(:array, "The messages so far", required: true, items: %{type: :object})
            maxContentSize(:integer, "Longest message accepted", required: true)
          end
        end,
      ChatReply:
        swagger_schema do
          properties do
            conversationId(:integer, "Conversation ID", required: true)
            response(:string, "The reply", required: true)
          end
        end
    }
  end
end
