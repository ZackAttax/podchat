require "test_helper"

class Users::RegistrationsControllerTest < ActionDispatch::IntegrationTest
  test "deletion requires a signed in listener" do
    assert_no_difference("User.count") do
      delete user_registration_path, params: { account_deletion: { confirmation: "DELETE" } }
    end
    assert_redirected_to new_user_session_path
  end

  test "the confirmation page explains what remains and rejects an unconfirmed deletion" do
    user = users(:one)
    sign_in user
    get edit_user_registration_path

    assert_response :success
    assert_select "section[aria-labelledby=delete-account-heading] p", text: /Your comments and replies will stay visible/
    assert_select "form[action=?] input[name='account_deletion[confirmation]']", user_registration_path

    assert_no_difference("User.count") do
      delete user_registration_path, params: { account_deletion: { confirmation: "cancel" } }
    end
    assert_response :unprocessable_content
    assert_select ".alert-danger", text: /Type DELETE/
    assert_equal user.id, comments(:one).reload.user_id
  end

  test "confirmed deletion works without posts and invalidates existing sessions and remember me" do
    password = "offline-test-password"
    user = User.create!(email: "deleting-listener@example.test", password: password, confirmed_at: Time.current)
    first = sign_in_in_session(user, password)
    other = sign_in_in_session(user, password)

    assert_difference("User.count", -1) do
      first.delete user_registration_path,
                   params: { account_deletion: { confirmation: "DELETE", user_id: users(:one).id } }
    end
    first.assert_response :see_other
    first.assert_redirected_to root_path
    assert User.exists?(users(:one).id)

    [first, other].each do |session|
      session.get podcasts_search_path
      session.assert_redirected_to new_user_session_path
    end

    replacement = User.create!(email: user.email, password: password, confirmed_at: Time.current)
    refute_equal user.id, replacement.id
    other.get edit_user_registration_path
    other.assert_redirected_to new_user_session_path
  end

  private

  def sign_in_in_session(user, password)
    open_session do |session|
      session.post user_session_path, params: { user: { email: user.email, password: password, remember_me: "1" } }
      session.assert_redirected_to root_path
      session.get podcasts_search_path
      session.assert_response :success
    end
  end
end
