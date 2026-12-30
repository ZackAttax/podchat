require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "new accounts without a username have a public name independent of email" do
    user = User.create!(email: "new-listener@example.test", password: "test-password",
      confirmed_at: Time.current)

    assert_equal "Listener #{user.id}", user.reload.public_username
    user.email = "changed@example.test"
    assert_equal "Listener #{user.id}", user.public_username
  end

  test "an email address cannot be saved as a username" do
    user = users(:one)
    user.username = user.email

    refute user.valid?
    assert user.errors[:username].present?
  end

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
