require "test_helper"

class RepliesControllerTest < ActionDispatch::IntegrationTest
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
    assert_redirected_to episode_path("MyString")
  end

  test "Turbo resets the form after posting" do
    sign_in users(:one)
    post comments_replies_create_path(comments(:one)), params: { reply: { content: "Yes", comment_id: comments(:one).id } }, as: :turbo_stream
    assert_turbo_stream action: :update, target: "reply-form"
  end
end
