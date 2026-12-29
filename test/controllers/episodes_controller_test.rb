require "test_helper"
require "active_record/testing/query_assertions"

class EpisodesControllerTest < ActionDispatch::IntegrationTest
  include ActiveRecord::Assertions::QueryAssertions

  test "episode requires authentication" do
    get episode_path("episode")
    assert_redirected_to new_user_session_path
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

    stub_const(Object, :SpotifyApi, spotify) do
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
        assert_select "li", text: /#{Regexp.escape(users(:two).email)}/, count: 5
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
