require "test_helper"

class CommentComponentTest < ViewComponent::TestCase
  test "renders comment details" do
    comment = comments(:one)
    render_inline CommentComponent.new(comment: comment)
    assert_selector "li##{comment.list_id}", text: comment.content
    assert_text "sample-listener"
    refute_text comment.user.email
  end

  test "renders a fallback author name for an account without a username" do
    comment = comments(:two)
    render_inline CommentComponent.new(comment: comment)
    assert_text "Listener #{comment.user_id}"
    refute_text comment.user.email
  end
end
