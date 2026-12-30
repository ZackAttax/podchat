require "application_system_test_case"

class DiscussionBrowserTestCase < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  driven_by :selenium, using: :headless_chrome

  def after_teardown
    # Each browser belongs to this test and is never reused by Capybara's session pool.
    @discussion_sessions&.each { |session| session.driver.quit }
  ensure
    super
  end

  private

  def open_discussion(user, episode_id)
    session = Capybara::Session.new(Capybara.current_driver, Capybara.app)
    (@discussion_sessions ||= []) << session

    using_session(session) do
      browser = page.driver.browser
      browser.execute_cdp("Network.enable")
      browser.execute_cdp("Network.setBlockedURLs", urls: ["https://*"])
      yield browser if block_given?

      sign_in user
      visit episode_path(episode_id)
      assert_turbo_cable_stream_source connected: true
    end

    session
  end
end
