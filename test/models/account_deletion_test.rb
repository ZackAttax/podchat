require "test_helper"
require "action_cable/test_helper"
require "turbo/broadcastable/test_helper"

class AccountDeletionTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper
  include ActionView::RecordIdentifier

  test "deletion preserves discussion data and updates only the deleted author's attribution" do
    author, peer = users(:one, :two)
    first, second = comments(:one, :two)
    own_reply = replies(:one)
    peer_reply = peer.replies.create!(comment: first, content: "Reply from another listener")
    cross_reply = author.replies.create!(comment: second, content: "Reply on someone else's comment")
    records = [first, second, own_reply, replies(:two), peer_reply, cross_reply]
    original = records.map { |record| record.attributes.except("user_id") }
    counts = [first.replies.count, second.replies.count]
    username = author.public_username
    email = author.email

    author.update!(spotify_uid: "old-provider-id", access_token: "offline-access",
                   refresh_token: "offline-refresh", token_expires_at: 1.hour.from_now)
    reset_token = author.send(:set_reset_password_token)

    updates = capture_turbo_stream_broadcasts(first.episode) do
      assert_broadcast_on("action_cable/#{author.id}", { type: "disconnect", reconnect: false }) do
        assert_difference("User.count", -1) { author.delete_account! }
      end
    end

    assert_equal original, records.map { |record| record.reload.attributes.except("user_id") }
    assert_equal counts, [first.replies.count, second.replies.count]
    [first, own_reply, cross_reply].each { |record| assert_nil record.user_id }
    [second, replies(:two), peer_reply].each { |record| assert_equal peer.id, record.reload.user_id }

    assert_nil User.find_by(id: author.id)
    assert_nil User.find_by(spotify_uid: "old-provider-id")
    assert_nil User.with_reset_password_token(reset_token)
    assert_equal [first, own_reply, cross_reply].map { |record| dom_id(record, :author) }.sort,
                 updates.map { |stream| stream["target"] }.sort
    updates.each do |stream|
      assert_equal "update", stream["action"]
      assert_equal "Deleted listener", stream.text
      refute_includes stream.to_html, username
      refute_includes stream.to_html, email
    end

    replacement = User.from_omniauth(uid: "old-provider-id", info: { email: email },
      credentials: { token: "new-offline-access", refresh_token: "new-offline-refresh", expires_at: 1.hour.from_now.to_i })
    assert replacement.persisted?
    refute_equal author.id, replacement.id
    assert_empty replacement.comments
    assert_empty replacement.replies
  end

  test "an interrupted transaction restores the account and its authorship without publishing deletion" do
    author = users(:one)
    comment = comments(:one)
    reply = replies(:one)

    assert_no_broadcasts("action_cable/#{author.id}") do
      assert_no_broadcasts(comment.episode) do
        User.transaction(requires_new: true) do
          author.delete_account!
          assert_nil User.find_by(id: author.id)
          assert_nil comment.reload.user_id
          assert_nil reply.reload.user_id
          raise ActiveRecord::Rollback
        end
      end
    end

    assert_equal "sample-listener", User.find(author.id).username
    assert_equal author.id, comment.reload.user_id
    assert_equal author.id, reply.reload.user_id
  end

  test "live post rendering reloads authorship that has already been removed" do
    author = users(:one)
    comment = comments(:one)
    reply = replies(:one)
    assert_equal author.public_username, comment.user.public_username
    assert_equal author.public_username, reply.user.public_username

    author.delete_account!
    streams = capture_turbo_stream_broadcasts(comment.episode) do
      comment.send(:append_new_comment)
      reply.append_new_reply
    end

    appended = streams.select { |stream| stream["action"] == "append" }
    assert_equal 2, appended.length
    appended.each do |stream|
      assert_includes stream.text, "Deleted listener"
      refute_includes stream.text, author.public_username
      refute_includes stream.text, author.email
    end
  end

  test "delayed comment creation never publishes a deleted author's rendered username" do
    comment = comments(:one)
    assert_safe_delayed_publication(comment, CommentComponent, comment.episode) do
      comment.send(:append_new_comment)
    end
  end

  test "delayed reply creation never publishes a deleted author's rendered username" do
    reply = replies(:one)
    assert_safe_delayed_publication(reply, ReplyComponent, reply.comment.episode) do
      reply.append_new_reply
    end
  end

  test "new comments and replies still require a listener" do
    comment = comments(:one)

    refute Comment.new(episode: comment.episode, content: "No author").valid?
    refute Reply.new(comment: comment, content: "No author").valid?
  end

  private

  def assert_safe_delayed_publication(post, component, episode)
    author = post.user
    username = author.public_username
    rendered_before_deletion = nil
    factory = Object.new
    factory.define_singleton_method(:new) do |**attributes|
      instance = component.new(**attributes)
      render = instance.method(:render_in)
      instance.define_singleton_method(:render_in) do |*args, **kwargs, &block|
        html = render.call(*args, **kwargs, &block)
        unless rendered_before_deletion
          rendered_before_deletion = html
          author.delete_account!
        end
        html
      end
      instance
    end

    streams = capture_turbo_stream_broadcasts(episode) do
      stub_const(Object, component.name.to_sym, factory) { yield }
    end

    assert_includes rendered_before_deletion, username
    attribution = streams.find_index { |stream| stream["target"] == dom_id(post, :author) }
    insertion = streams.find_index { |stream| stream["action"] == "append" }
    assert_operator attribution, :<, insertion
    assert_includes streams[insertion].text, "Deleted listener"
    refute_includes streams[insertion].text, username
  end
end
