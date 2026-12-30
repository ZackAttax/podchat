require "application_system_test_case"

class AccountDeletionSystemTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include ActionView::RecordIdentifier

  driven_by :selenium, using: :headless_chrome

  test "deleting an account disconnects its other browser and anonymizes open discussions" do
    author, observer = users(:one, :two)
    comment = comments(:one)
    reply = replies(:one)
    episode_id = comment.episode
    collapsed = observer.comments.create!(episode: episode_id, timestamp: 9_000, content: "Collapsed thread")
    delayed_reply = author.replies.create!(comment: collapsed, content: "Delayed expansion")
    show = Struct.new(:id, :name).new("show", "Example Show")
    episode = Struct.new(:id, :name, :uri, :external_urls, :show).new(
      episode_id, "Example Episode", "spotify:episode:#{episode_id}",
      { "spotify" => "https://open.spotify.com/episode/#{episode_id}" }, show
    )
    spotify = Object.new
    spotify.define_singleton_method(:find_episode) { |_id| episode }

    stub_spotify_api(find_episode: spotify.method(:find_episode)) do
      other_author_session = browser_session(author, episode_path(episode_id))
      observer_session = browser_session(observer, episode_path(episode_id))
      reconnecting_session = browser_session(observer, episode_path(episode_id))
      deleting_session = browser_session(author, root_path)

      using_session(other_author_session) { assert_turbo_cable_stream_source connected: true }
      using_session(observer_session) do
        assert_turbo_cable_stream_source connected: true
        assert_selector "##{dom_id(comment, :author)}", text: author.public_username
        find("#comment-#{comment.id}-link-to-replies").click
        assert_selector "##{dom_id(reply, :author)}", text: author.public_username
        within("##{comment.replies_list_id}") { fill_in "Add your reply", with: "Draft on a retained discussion" }
        execute_script(<<~JS, collapsed.replies_list_id)
          const target = arguments[0]
          document.addEventListener("turbo:before-stream-render", function holdExpansion(event) {
            if (event.target.action !== "update" || event.target.target !== target) return
            document.removeEventListener("turbo:before-stream-render", holdExpansion, true)
            event.preventDefault()
            window.delayedExpansion = event.target.outerHTML
            document.documentElement.dataset.expansionHeld = "true"
          }, true)
        JS
        find("#comment-#{collapsed.id}-link-to-replies").click
        assert_selector "html[data-expansion-held]"
        assert_no_selector "##{dom_id(delayed_reply, :author)}"
      end

      using_session(reconnecting_session) do
        assert_turbo_cable_stream_source connected: true
        find("#comment-#{comment.id}-link-to-replies").click
        assert_selector "##{dom_id(reply, :author)}", text: author.public_username
        within("##{comment.replies_list_id}") { fill_in "Add your reply", with: "Offline draft" }
        execute_script("document.querySelector('turbo-cable-stream-source').subscription.consumer.disconnect()")
        assert_turbo_cable_stream_source connected: false
      end

      using_session(deleting_session) do
        click_link "Account settings"
        assert_text "Your comments and replies will stay visible"
        fill_in "Type DELETE to confirm", with: "DELETE"
        click_button "Delete my account"
        assert_current_path root_path
        assert_link "Sign in"
      end

      using_session(reconnecting_session) do
        assert_selector "##{dom_id(reply, :author)}", text: author.public_username
        execute_script("document.querySelector('turbo-cable-stream-source').subscription.consumer.connect()")
        assert_selector "##{dom_id(comment, :author)}", text: "Deleted listener"
        assert_selector "##{dom_id(reply, :author)}", text: "Deleted listener"
        within("##{comment.replies_list_id}") { assert_field "Add your reply", with: "Offline draft" }
      end

      using_session(other_author_session) do
        assert_turbo_cable_stream_source connected: false
        refresh
        assert_current_path new_user_session_path
      end

      using_session(observer_session) do
        assert_selector "##{dom_id(comment, :author)}", text: "Deleted listener"
        assert_selector "##{dom_id(reply, :author)}", text: "Deleted listener"
        within("##{comment.replies_list_id}") { assert_field "Add your reply", with: "Draft on a retained discussion" }
        execute_script("Turbo.renderStreamMessage(window.delayedExpansion)")
        assert_selector "##{dom_id(delayed_reply, :author)}", text: "Deleted listener"
        assert_text delayed_reply.content

        refresh
        assert_selector "##{dom_id(comment, :author)}", text: "Deleted listener"
        find("#comment-#{comment.id}-link-to-replies", text: "1 Reply").click
        assert_selector "##{dom_id(reply, :author)}", text: "Deleted listener"
        assert_no_text author.public_username
      end
    end
  end

  def after_teardown
    @deletion_sessions&.each { |session| session.driver.quit }
  ensure
    super
  end

  private

  def browser_session(user, path)
    session = Capybara::Session.new(Capybara.current_driver, Capybara.app)
    (@deletion_sessions ||= []) << session
    using_session(session) do
      browser = page.driver.browser
      browser.execute_cdp("Network.enable")
      browser.execute_cdp("Network.setBlockedURLs", urls: ["https://*"])
      sign_in user
      visit path
    end

    session
  end
end
