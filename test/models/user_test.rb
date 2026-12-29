require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "Spotify signup stores the provider id and retains a non-rotated refresh token" do
    user = User.from_omniauth(uid: "abc", info: { email: "listener@example.test" },
      credentials: { token: "first", refresh_token: "refresh", expires_at: 1.hour.from_now.to_i })
    assert user.persisted?
    assert_equal "abc", user.spotify_uid
    assert user.confirmed?
    user.update_tokens(access_token: "second", expires_in: 3600)
    assert_equal "refresh", user.reload.refresh_token
    assert_equal "second", user.access_token
  end
end
