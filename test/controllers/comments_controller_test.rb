require "test_helper"
require "action_cable/test_helper"

class CommentsControllerTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  test "an array-shaped comment returns a bad request without saving or broadcasting" do
    sign_in users(:one)

    assert_no_difference("Comment.count") do
      assert_no_broadcasts(draft[:episode]) do
        post comments_create_path(format: :turbo_stream), params: { comment: [draft] }
      end
    end
    assert_response :bad_request
  end

  test "only members can post" do
    post comments_create_path
    assert_redirected_to new_user_session_path
  end

  test "a successful post redirects to the episode and renders the saved comment" do
    sign_in users(:one)
    assert_difference("Comment.count") do
      post comments_create_path, params: { comment: draft }
    end
    assert_response :see_other
    assert_redirected_to episode_path(draft[:episode])

    show = Struct.new(:id, :name).new("show", "Example Show")
    episode = Struct.new(:id, :name, :uri, :external_urls, :show)
                    .new(draft[:episode], "Example Episode", "spotify:episode:#{draft[:episode]}",
                         { "spotify" => "https://open.spotify.com/episode/#{draft[:episode]}" }, show)
    spotify = Object.new
    spotify.define_singleton_method(:find_episode) { |_id| episode }
    stub_spotify_api(find_episode: spotify.method(:find_episode)) { follow_redirect! }

    comment = Comment.find_by!(content: draft[:content])
    assert_response :success
    assert_select "#comment-list li[id=?]", comment.list_id do
      assert_select "p", text: draft[:content]
      assert_select "span", text: "01:00:00"
    end
  end

  test "Turbo resets the form after broadcasting the successful comment" do
    sign_in users(:one)
    assert_broadcasts(draft[:episode], 1) do
      post comments_create_path, params: { comment: draft.merge(timestamp: "0") }, as: :turbo_stream
    end

    assert_response :success
    assert_turbo_stream action: :replace, target: "comment-form" do
      assert_select "textarea[name='comment[content]']", text: ""
      assert_select "input[name='comment[timestamp]'][disabled]"
      assert_select "button[name='comment[timestamp]'][value='0']", text: "Post at 00:00:00"
    end
  end

  test "an invalid HTML post renders the draft with actionable errors" do
    sign_in users(:one)
    invalid = draft.merge(episode: "bad episode", timestamp: "12ms")
    assert_no_difference("Comment.count") do
      assert_no_broadcasts(invalid[:episode]) do
        post comments_create_path, params: { comment: invalid }
      end
    end

    assert_response :unprocessable_content
    assert_select "[role='alert'] li", text: /Spotify episode ID/
    assert_select "[role='alert'] li", text: /whole number/
    assert_select "textarea[name='comment[content]']", text: draft[:content]
    assert_select "input[name='comment[episode]'][value='bad episode']"
    assert_select "input[name='comment[timestamp]'][value='12ms']"
  end

  test "an invalid Turbo post preserves the draft and never broadcasts success" do
    sign_in users(:one)
    oversized = "a" * (Comment::MAX_CONTENT_LENGTH + 1)
    assert_no_difference("Comment.count") do
      assert_no_broadcasts(draft[:episode]) do
        post comments_create_path, params: { comment: draft.merge(content: oversized) }, as: :turbo_stream
      end
    end

    assert_turbo_stream status: :unprocessable_content, action: :replace, target: "comment-form" do
      assert_select "[role='alert'] li", text: /too long/
      assert_select "textarea[name='comment[content]']", text: oversized
      assert_select "form[data-timestamp-captured='true'] input[name='comment[timestamp]'][value='3600000']"
    end
  end

  private

  def draft
    { episode: comments(:one).episode, content: "My original draft", timestamp: "3600000" }
  end
end
