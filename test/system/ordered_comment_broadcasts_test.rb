require "application_system_test_case"

class OrderedCommentBroadcastsTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  driven_by :selenium, using: :headless_chrome

  test "two listeners see the same order as a fresh episode page" do
    episode_id = "EpisodeFixture00000002"
    show = Struct.new(:id, :name).new("show", "Example Show")
    episode = Struct.new(:id, :name, :uri, :external_urls, :show)
                    .new(episode_id, "Example Episode", "spotify:episode:#{episode_id}",
                         { "spotify" => "https://open.spotify.com/episode/#{episode_id}" }, show)
    spotify = Object.new
    spotify.define_singleton_method(:find_episode) { |_id| episode }

    stub_const(SpotifyApi, :CATALOG, spotify) do
      open_episode(:poster, users(:one), episode_id)
      open_episode(:observer, users(:two), episode_id)

      using_session(:observer) do
        execute_script(<<~JS)
          document.addEventListener("turbo:before-stream-render", function holdFirst(event) {
            const stream = event.target
            if (stream.target !== "comment-list") return
            document.removeEventListener("turbo:before-stream-render", holdFirst, true)
            event.preventDefault()
            window.heldComment = stream.outerHTML
          }, true)
        JS
      end

      using_session(:poster) do
        first = post_comment("First comment", 2_000)
        last = post_comment("Last comment", 4_000)
        using_session(:observer) do
          assert_selector "#comment-list > li", text: "Last comment"
          assert_no_text "First comment"
          execute_script("Turbo.renderStreamMessage(window.heldComment)")
          assert_comment_order([first, last])
        end
        middle = post_comment("Middle comment", 3_000)
        earliest = post_comment("Earliest comment", 1_000)
        tied = post_comment("Tied comment", 3_000)

        expected = [earliest, first, middle, tied, last]
        assert_comment_order(expected)
        open_replies(first)
        using_session(:observer) do
          assert_comment_order(expected)
          open_replies(first)
        end

        within("##{first.replies_list_id}") do
          fill_in "reply_content", with: "A live reply"
          click_button "Post"
          assert_field "reply_content", with: ""
        end

        using_session(:observer) do
          assert_selector "##{first.replies_list_id}-list > li", text: "A live reply", count: 1
          refresh
          assert_comment_order(expected)
        end
      end
    end
  end

  def after_teardown
    # Close our browsers before Capybara tries to clear storage for every origin.
    @browser_drivers&.each(&:quit)
  ensure
    super
  end

  private

  def open_episode(session, user, episode_id)
    using_session(session) do
      # The app renders an external player script and artwork. The test uses
      # the local form and Cable connection with a synthetic episode instead.
      driver = page.driver
      (@browser_drivers ||= []) << driver
      browser = driver.browser
      browser.execute_cdp("Network.enable")
      browser.execute_cdp("Network.setBlockedURLs", urls: ["https://*"])

      sign_in user
      visit episode_path(episode_id)
      assert_turbo_cable_stream_source connected: true
      assert_no_selector "#comment-list > li"
    end
  end

  def post_comment(content, timestamp)
    fill_in "Add your comment", with: content
    execute_script(<<~JS, timestamp)
      const form = document.querySelector("#new_comment_form")
      const position = form.querySelector("#comment_timestamp")
      position.disabled = false
      position.value = arguments[0]
      form.requestSubmit()
    JS
    assert_selector "#comment-list > li", text: content
    assert_field "Add your comment", with: ""
    Comment.find_by!(content: content)
  end

  def open_replies(comment)
    find("#comment-#{comment.id}-link-to-replies").click
    assert_selector "##{comment.replies_list_id}-list"
  end

  def assert_comment_order(expected)
    selector = "#comment-list > li"
    assert_selector selector, count: expected.length
    assert_equal expected.map(&:list_id), all(selector).map { |item| item[:id] }
    assert_no_selector "#comment-list li li"
  end
end
