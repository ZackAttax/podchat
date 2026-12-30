require "test_helper"

class Users::OmniauthCallbacksControllerTest < ActionDispatch::IntegrationTest
  test "a profile without email cannot sign in or create a user" do
    previous_mode = OmniAuth.config.test_mode
    previous_auth = OmniAuth.config.mock_auth[:spotify]
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:spotify] = OmniAuth::AuthHash.new(provider: "spotify", uid: "abc", info: {})
    assert_no_difference("User.count") { get user_spotify_omniauth_callback_path }
    assert_redirected_to new_user_session_path
    assert_match "email", flash[:alert]
  ensure
    OmniAuth.config.mock_auth[:spotify] = previous_auth
    OmniAuth.config.test_mode = previous_mode
  end
end
