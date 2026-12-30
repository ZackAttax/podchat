require "test_helper"
require "action_cable/test_helper"
require "turbo/broadcastable/test_helper"

class RepliesControllerTest < ActionDispatch::IntegrationTest
  include Turbo::Broadcastable::TestHelper

  test "an array-shaped reply returns a bad request without saving or broadcasting" do
    comment = comments(:one)
    sign_in users(:one)

    assert_no_difference("Reply.count") do
      assert_no_broadcasts(comment.episode) do
        post comments_replies_create_path(comment, format: :turbo_stream), params: { reply: [{ content: "One" }] }
      end
    end
    assert_response :bad_request
  end

  test "only members can post" do
    post comments_replies_create_path(comments(:one))
    assert_redirected_to new_user_session_path
  end

  test "expanding a thread renders public reply names without private email" do
    sign_in users(:two)
    reply = replies(:one)

    get comments_replies_index_path(reply.comment, format: :turbo_stream)

    assert_turbo_stream action: :update, target: reply.comment.replies_list_id
    assert_includes response.body, "sample-listener"
    refute_includes response.body, reply.user.email
  end

  test "posting returns to the episode" do
    sign_in users(:one)
    assert_difference("Reply.count") do
      post comments_replies_create_path(comments(:one)), params: { reply: { content: "Yes", comment_id: comments(:one).id } }
    end
    assert_redirected_to episode_path(comments(:one).episode)
  end

  test "the nested route and authenticated listener determine the reply associations" do
    comment = comments(:one)
    other = comments(:two)
    sign_in users(:one)

    assert_difference("Reply.count") do
      post comments_replies_create_path(comment), params: {
        comment_id: other.id, reply: { content: "Correctly routed", comment_id: other.id, user_id: other.user_id }
      }
    end

    assert_response :see_other
    reply = Reply.find_by!(content: "Correctly routed")
    assert_equal comment, reply.comment
    assert_equal users(:one), reply.user
  end

  test "missing or malformed parent IDs return not found without creating replies" do
    sign_in users(:one)
    existing = comments(:one)
    missing = Comment.maximum(:id) + 1

    assert_no_difference("Reply.count") do
      assert_no_broadcasts(existing.episode) do
        get comments_replies_index_path(missing)
        assert_response :not_found
        get comments_replies_hide_path(missing, format: :turbo_stream)
        assert_response :not_found

        post comments_replies_create_path(missing), params: { reply: { content: "Missing", comment_id: existing.id } }
        assert_response :not_found
        post comments_replies_create_path("#{existing.id}suffix"), params: { reply: { content: "Malformed" } }, as: :turbo_stream
        assert_response :not_found
      end
    end
  end

  test "an oversized HTML reply preserves the draft and explains how to fix it" do
    comment = comments(:one)
    draft = "a" * (Reply::MAX_CONTENT_LENGTH + 1)
    sign_in users(:one)

    assert_no_difference("Reply.count") do
      assert_no_broadcasts(comment.episode) do
        post comments_replies_create_path(comment), params: { reply: { content: draft } }
      end
    end

    assert_response :unprocessable_content
    assert_select "[role='alert'] li", text: /too long/
    assert_select "form[action=?][data-turbo=false]", comments_replies_create_path(comment) do
      assert_select "textarea[name='reply[content]']", text: draft
    end
  end

  test "a blank Turbo reply replaces only its thread form with errors" do
    comment = comments(:two)
    sign_in users(:one)

    assert_no_difference("Reply.count") do
      assert_no_broadcasts(comment.episode) do
        post comments_replies_create_path(comment), params: { reply: { content: "   " } }, as: :turbo_stream
      end
    end

    target_id = ActionView::RecordIdentifier.dom_id(comment, :reply_form)
    assert_turbo_stream status: :unprocessable_content, action: :replace, target: target_id do
      assert_select "##{target_id} [role='alert'] li", text: /can't be blank/
      assert_select "form[action=?]", comments_replies_create_path(comment)
    end
    assert_select "turbo-stream", count: 1
  end

  test "Turbo resets just the submitted form and broadcasts one reply with the thread count" do
    comment = comments(:two)
    sign_in users(:one)

    broadcasts = capture_turbo_stream_broadcasts(comment.episode) do
      assert_difference("Reply.count") do
        post comments_replies_create_path(comment), params: { reply: { content: "One live reply" } }, as: :turbo_stream
      end
    end

    target_id = ActionView::RecordIdentifier.dom_id(comment, :reply_form)
    assert_turbo_stream action: :replace, target: target_id do
      assert_select "##{target_id} form[action=?]", comments_replies_create_path(comment) do
        assert_select "textarea[name='reply[content]']", text: ""
        assert_select "input[name='reply[comment_id]']", count: 0
      end
    end
    assert_select "turbo-stream", count: 1
    assert_equal [
      ["update_reply_count", "comment-#{comment.id}-link-to-replies", "2 Replies"],
      ["append", "#{comment.replies_list_id}-list", "One live reply"]
    ], broadcasts.map { |stream| [stream["action"], stream["target"], stream.css("p").first&.text || stream.text.strip] }
    assert_equal "2", broadcasts.first["data-reply-count"]
  end
end
