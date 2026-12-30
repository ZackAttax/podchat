require "application_system_test_case"

class SignInTest < ApplicationSystemTestCase
  test "a signed-out visitor can reach the sign-in form from the landing page" do
    # Use a fresh browser because Chrome 158+ rejects Capybara 3.40's storage reset.
    @browser_session = Capybara::Session.new(Capybara.current_driver, Capybara.app)

    using_session(@browser_session) do
      visit root_path
      click_link "Sign in", exact: true

      assert_current_path "/users/sign_in"
      within "form[action='#{user_session_path}']" do
        assert_field "Email", type: "email"
        assert_field "Password", type: "password"
        assert_button "Log In"
      end
    end
  end

  def before_teardown
    return super unless @browser_session

    # Rails captures failure screenshots in this hook.
    using_session(@browser_session) { super }
  ensure
    @browser_session&.driver&.quit
  end
end
