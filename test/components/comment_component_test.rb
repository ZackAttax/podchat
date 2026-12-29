require "test_helper"

class CommentComponentTest < ViewComponent::TestCase
  test "renders comment details" do
    comment = comments(:one)
    render_inline CommentComponent.new(comment: comment)
    assert_selector "li##{comment.list_id}", text: comment.content
  end

  test "shows historical comments even when playback position is unknown" do
    comment = comments(:one)
    comment.timestamp = 0
    comment.legacy_values = { "timestamp" => -10 }

    render_inline CommentComponent.new(comment: comment)

    assert_text comment.content
    assert_text "Timestamp unavailable"
    refute_text "00:00:00"
  end
end
