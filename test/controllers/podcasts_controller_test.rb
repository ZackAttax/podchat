require "test_helper"

class PodcastsControllerTest < ActionDispatch::IntegrationTest
  test "home offers sign in and search requires authentication" do
    get root_path
    assert_response :success
    assert_select "a[href=?]", new_user_session_path
    get podcasts_search_path
    assert_redirected_to new_user_session_path
  end

  test "members can open search without Spotify credentials" do
    sign_in users(:one)
    get podcasts_search_path
    assert_response :success
    assert_select "input[name=query]"
  end

  test "show requires authentication" do
    get podcasts_show_path("show")
    assert_redirected_to new_user_session_path
  end
end
