require "test_helper"
require "action_cable/test_helper"
require "turbo/broadcastable/test_helper"

class CommentBroadcastTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  test "broadcasts each comment in episode order without targeting another episode" do
    @episode = "EpisodeFixture00000002"

    assert_no_broadcasts(comments(:one).episode) do
      first = assert_insertion(timestamp: 2_000, action: "prepend", target: "comment-list")
      last = assert_insertion(timestamp: 4_000, action: "after", target: first.list_id)
      middle = assert_insertion(timestamp: 3_000, action: "after", target: first.list_id)
      earliest = assert_insertion(timestamp: 1_000, action: "prepend", target: "comment-list")
      tied = assert_insertion(timestamp: 3_000, action: "after", target: middle.list_id, created_at: 1.day.ago)
      next_tied = assert_insertion(timestamp: 3_000, action: "after", target: tied.list_id)

      assert_equal [earliest, first, middle, tied, next_tied, last],
                   Comment.by_episode_in_order_by_timestamp(@episode).to_a
    end
  end

  private

  def assert_insertion(timestamp:, action:, target:, **attributes)
    comment = users(:one).comments.build(episode: @episode, content: "A live comment",
                                        timestamp: timestamp, **attributes)
    streams = capture_turbo_stream_broadcasts(@episode) { comment.save! }

    assert_equal [[action, target]], streams.map { |stream| [stream["action"], stream["target"]] }
    assert_equal [comment.list_id], streams.first.css("template > li").map { |item| item["id"] }
    comment
  end
end
