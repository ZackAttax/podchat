require "test_helper"

class CommentComponentTest < ViewComponent::TestCase
  test "renders comment details" do
    comment = comments(:one)
    render_inline CommentComponent.new(comment: comment)
    assert_selector "li##{comment.list_id}", text: comment.content
  end
end
