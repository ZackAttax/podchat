require "test_helper"

class ReplyComponentTest < ViewComponent::TestCase
  test "renders reply details" do
    reply = replies(:one)
    render_inline ReplyComponent.new(reply: reply)
    assert_text reply.content
    assert_text "sample-listener"
    refute_text reply.user.email
  end

  test "renders a fallback author name for an account without a username" do
    reply = replies(:two)
    render_inline ReplyComponent.new(reply: reply)
    assert_text "Listener #{reply.user_id}"
    refute_text reply.user.email
  end
end
