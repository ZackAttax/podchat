require "test_helper"
require "action_cable/test_helper"
require "turbo/broadcastable/test_helper"

class CommentTest < ActiveSupport::TestCase
  setup do
    @attributes = { user: users(:one), episode: comments(:one).episode, content: "Hello", timestamp: 0 }
  end

  test "validates raw milliseconds before integer casting" do
    [nil, "", "unavailable", "12ms", "1.5", "0x10", -1, 1.5, Comment::TIMESTAMP_RANGE.end + 1].each do |input|
      comment = Comment.new(@attributes.merge(timestamp: input))
      refute comment.valid?, "accepted timestamp #{input.inspect}"
      assert comment.errors[:timestamp].any?
    end

    assert Comment.new(@attributes.merge(timestamp: "0")).valid?
  end

  test "requires bounded nonblank content and an episode ID" do
    [" \n\t", "\u00a0", "", "a" * (Comment::MAX_CONTENT_LENGTH + 1)].each do |content|
      comment = Comment.new(@attributes.merge(content: content))
      refute comment.valid?
      assert comment.errors[:content].any?
    end

    [nil, "invalid/episode", "spotify:episode:#{@attributes[:episode]}", @attributes[:episode] + "\n"].each do |episode|
      comment = Comment.new(@attributes.merge(episode: episode))
      refute comment.valid?
      assert comment.errors[:episode].any?
    end

    assert Comment.new(@attributes.merge(content: "é" * Comment::MAX_CONTENT_LENGTH)).valid?
  end

  test "formats zero, hour boundaries, and unknown historical timestamps" do
    comment = Comment.new(@attributes)
    { 0 => "00:00:00", 3_599_999 => "00:59:59", 3_600_000 => "01:00:00", 86_400_000 => "24:00:00" }.each do |position, formatted|
      comment.timestamp = position
      assert_equal formatted, comment.human_readable_timestamp
    end

    [nil, -1].each do |position|
      comment.timestamp = position
      assert_nil comment.human_readable_timestamp
    end

    comment.timestamp = 0
    comment.legacy_values = { "timestamp" => nil }
    assert_nil comment.human_readable_timestamp
  end

  test "keeps the submitted timestamp when matching playback did not report valid progress" do
    user = users(:one)
    user.update!(access_token: "offline-test-token", token_expires_at: 1.hour.from_now)
    playback = { "item" => { "id" => @attributes[:episode] } }
    spotify = Object.new
    spotify.define_singleton_method(:get_currently_playing) { |_token| playback }

    stub_const(Object, :SpotifyApi, spotify) do
      assert_equal 3_600_000, Comment.create!(@attributes.merge(timestamp: 3_600_000)).reload.timestamp
      playback["progress_ms"] = -1
      assert_equal 7_500, Comment.create!(@attributes.merge(timestamp: 7_500)).reload.timestamp

      playback["item"]["id"] = "OtherEpisode0000000001"
      playback["progress_ms"] = 900
      assert_equal 7_500, Comment.create!(@attributes.merge(timestamp: 7_500)).reload.timestamp

      playback["item"]["id"] = @attributes[:episode]
      playback["progress_ms"] = 0
      assert_equal 0, Comment.create!(@attributes.merge(timestamp: 7_500)).reload.timestamp
    end
  end

  test "postgres rejects invalid writes that bypass model validation" do
    attributes = @attributes.except(:user).merge(user_id: users(:one).id)
    invalid = [
      { timestamp: nil }, { timestamp: -1 }, { content: nil }, { content: "\t \u00a0" },
      { content: "a" * (Comment::MAX_CONTENT_LENGTH + 1) }, { episode: nil }, { episode: "bad" }
    ]

    invalid.each do |overrides|
      assert_raises(ActiveRecord::StatementInvalid, "accepted #{overrides.keys.join(', ')}") do
        Comment.transaction(requires_new: true) do
          Comment.insert_all!([attributes.merge(overrides)])
        end
      end
    end
  end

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
