require "test_helper"

class EpisodesControllerTest < ActionDispatch::IntegrationTest
  test "episode requires authentication" do
    get episode_path("episode")
    assert_redirected_to new_user_session_path
  end
end
