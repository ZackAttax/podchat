require "test_helper"
require "action_cable/test_helper"
require "turbo/broadcastable/test_helper"

class CommentBroadcastTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  test "broadcasts each comment to its episode list without relying on a predecessor" do
    @episode = "EpisodeFixture00000002"

    assert_no_broadcasts(comments(:one).episode) do
      first = assert_insertion(timestamp: 2_000)
      last = assert_insertion(timestamp: 4_000)
      middle = assert_insertion(timestamp: 3_000)
      earliest = assert_insertion(timestamp: 1_000)
      tied = assert_insertion(timestamp: 3_000, created_at: 1.day.ago)
      next_tied = assert_insertion(timestamp: 3_000)

      assert_equal [earliest, first, middle, tied, next_tied, last],
                   Comment.by_episode_in_order_by_timestamp(@episode).to_a
    end
  end

  private

  def assert_insertion(timestamp:, **attributes)
    comment = users(:one).comments.build(episode: @episode, content: "A live comment",
                                        timestamp: timestamp, **attributes)
    streams = capture_turbo_stream_broadcasts(@episode) { comment.save! }

    assert_equal [["append", "comment-list"]], streams.map { |stream| [stream["action"], stream["target"]] }
    assert_equal [comment.list_id], streams.first.css("template > li").map { |item| item["id"] }
    comment
  end
end
