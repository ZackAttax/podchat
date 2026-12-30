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

    stub_const(SpotifyApi, :CATALOG, Object.new) do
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
end
