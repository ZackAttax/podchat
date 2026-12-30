require "test_helper"
require "action_cable/test_helper"
require "turbo/broadcastable/test_helper"

class CommentTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  test "live comments broadcast the author's username without their email" do
    author = users(:one)
    episode = comments(:one).episode

    streams = capture_turbo_stream_broadcasts(episode) do
      author.comments.create!(episode: episode, content: "Live comment", timestamp: 0)
    end

    assert_equal ["append"], streams.map { |stream| stream["action"] }
    assert_includes streams.first.text, "sample-listener"
    refute_includes streams.first.to_html, author.email
  end
end
