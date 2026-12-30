require "test_helper"
require "action_cable/test_helper"
require "turbo/broadcastable/test_helper"

class ReplyTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  test "live replies broadcast the author's fallback name without their email" do
    author = users(:two)
    comment = comments(:one)

    streams = capture_turbo_stream_broadcasts(comment.episode) do
      comment.replies.create!(user: author, content: "Live reply")
    end

    append = streams.find { |stream| stream["action"] == "append" }
    assert append
    assert_includes append.text, "Listener #{author.id}"
    refute_includes streams.map(&:to_html).join, author.email
  end
end
