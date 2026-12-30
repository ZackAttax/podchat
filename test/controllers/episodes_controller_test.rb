require "test_helper"

class EpisodesControllerTest < ActionDispatch::IntegrationTest
  test "episode requires authentication" do
    get episode_path("episode")
    assert_redirected_to new_user_session_path
  end

  test "discussion recovery requires authentication" do
    get episode_discussion_path(comments(:one).episode)
    assert_redirected_to new_user_session_path
  end

  test "discussion recovery includes ordered comments and only the requested episode's expanded replies" do
    sign_in users(:one)
    expanded = comments(:one)
    collapsed = comments(:two)
    outside = Comment.create!(user: users(:one), episode: "EpisodeFixture00000002", timestamp: 0, content: "Other episode")
    expanded.replies.create!(user: users(:one), content: "Expanded reply")
    collapsed.replies.create!(user: users(:one), content: "Collapsed reply")
    outside.replies.create!(user: users(:one), content: "Unrelated reply")

    stub_spotify_api(find_episode: ->(*) { flunk "Recovery should not call Spotify" }) do
      get episode_discussion_path(expanded.episode), params: { expanded: [expanded.id, outside.id] }
    end

    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select "[data-discussion-comments] > li" do |items|
      assert_equal [expanded, collapsed].sort_by(&:id).map(&:list_id), items.map { |item| item["id"] }
    end
    assert_select "#comment-#{collapsed.id}-link-to-replies", text: "2 Replies"
    assert_select "[data-replies-for=?] li", expanded.id.to_s, text: /Expanded reply/
    refute_includes response.body, "Collapsed reply"
    refute_includes response.body, "Unrelated reply"
    assert_select "form, #embed-iframe", count: 0
  end
  test "collapsed threads use one grouped count query as the discussion grows" do
    sign_in users(:one)
    episode_id = comments(:one).episode
    show = Struct.new(:id, :name).new("show", "Example Show")
    episode = Struct.new(:id, :name, :uri, :external_urls, :show)
                    .new(episode_id, "Example Episode", "spotify:episode:#{episode_id}",
                         { "spotify" => "https://open.spotify.com/episode/#{episode_id}" }, show)
    spotify = Object.new
    spotify.define_singleton_method(:find_episode) { |_id| episode }

    stub_spotify_api(find_episode: spotify.method(:find_episode)) do
      load_collapsed_discussion(episode_id)
      assert_select "#comment-list > li", count: 2
      assert_select "#comment-#{comments(:one).id}-link-to-replies", text: "1 Reply"

      extra_comments = (1..24).map do |timestamp|
        { episode: episode_id, timestamp: timestamp, content: "Additional comment", user_id: users(:one).id }
      end
      ids = Comment.insert_all!(extra_comments, returning: [:id]).rows.flatten
      Reply.insert_all!(ids.drop(1).flat_map do |id|
        Array.new(5) { { comment_id: id, user_id: users(:two).id, content: "Deferred reply body" } }
      end)

      load_collapsed_discussion(episode_id)
      assert_select "#comment-list > li", count: 26
      assert_select "#comment-#{ids.first}-link-to-replies", text: "0 Replies"
      assert_select "#comment-#{ids.last}-link-to-replies", text: "5 Replies"
      refute_includes response.body, "Deferred reply body"

      get comments_replies_index_path(ids.last, format: :turbo_stream)
      assert_turbo_stream action: :update, target: "comment-#{ids.last}-replies" do
        assert_select "li", text: /Deferred reply body/, count: 5
        assert_select "li", text: /#{Regexp.escape(users(:two).public_username)}/, count: 5
      end

      assert_queries_match(/\bFROM "replies"/, count: 1) do
        assert_queries_match(/\ASELECT COUNT\(.* FROM "replies"/, count: 1) do
          get comments_replies_hide_path(ids.last, format: :turbo_stream)
        end
      end
      assert_turbo_stream action: :replace, target: "hide-comment-#{ids.last}-link-to-replies" do
        assert_select "a", text: "5 Replies"
      end
    end
  end

  private

  def load_collapsed_discussion(episode_id)
    assert_queries_match(/\bFROM "(comments|replies)"/, count: 2) do
      assert_queries_match(/\ASELECT COUNT\(.* FROM "replies".* GROUP BY /, count: 1) do
        get episode_path(episode_id)
      end
    end

    assert_response :success
  end
end
