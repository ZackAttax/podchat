require "test_helper"

class ReplyComponentTest < ViewComponent::TestCase
  test "renders reply details" do
    reply = replies(:one)
    render_inline ReplyComponent.new(reply: reply)
    assert_text reply.content
    assert_text reply.user.email
  end
end
