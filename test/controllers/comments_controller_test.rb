require "test_helper"

class CommentsControllerTest < ActionDispatch::IntegrationTest
  test "only members can post" do
    post comments_create_path
    assert_redirected_to new_user_session_path
  end

  test "posting returns to the episode" do
    sign_in users(:one)
    assert_difference("Comment.count") do
      post comments_create_path, params: { comment: { content: "Hello", episode: "MyString" } }
    end
    assert_redirected_to episode_path("MyString")
  end

  test "Turbo resets the form after posting" do
    sign_in users(:one)
    post comments_create_path, params: { comment: { content: "Hello", episode: "MyString" } }, as: :turbo_stream
    assert_turbo_stream action: :replace, target: "comment-form"
  end
end
