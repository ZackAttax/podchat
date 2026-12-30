require "application_system_test_case"

class CommentDraftTimestampTest < ApplicationSystemTestCase
  include Warden::Test::Helpers

  driven_by :selenium, using: :headless_chrome, screen_size: [1200, 900],
            options: { name: :comment_timestamp_chrome } do |options|
    options.add_argument("--disable-background-networking")
    options.add_argument("--no-proxy-server")
    options.add_argument("--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE 127.0.0.1")
  end

  def teardown
    # The simulated player is installed for every document in this browser session.
    page.driver.quit
    Warden.test_reset!
    super
  end

  test "the first input captures playback and the next draft captures a fresh position" do
    with_episode do
      play_at(735_000)
      fill_in "Add your comment", with: "First timestamped draft"
      page.execute_script("document.getElementById('comment_content').blur()")
      play_at(765_000)
      assert_position "00:12:15"
      click_button "Post", exact: true

      assert_field "Add your comment", with: ""
      assert_equal 735_000, Comment.find_by!(content: "First timestamped draft").timestamp
      assert_position "00:12:45"

      fill_in "Add your comment", with: "Second timestamped draft"
      play_at(780_000)
      assert_position "00:12:45"
      click_button "Post", exact: true

      assert_field "Add your comment", with: ""
      assert_equal 765_000, Comment.find_by!(content: "Second timestamped draft").timestamp
      assert_position "00:13:00"
    end
  end

  test "a failed submission keeps the draft position through a retry" do
    with_episode do
      play_at(735_000)
      fill_in "Add your comment", with: "   "
      play_at(765_000)
      click_button "Post", exact: true

      assert_selector "#comment-form [role='alert']", text: "Content can't be blank"
      assert_field "Add your comment", with: "   "
      assert_position "00:12:15"
      play_at(780_000)
      fill_in "Add your comment", with: "Corrected timestamped draft"
      assert_position "00:12:15"
      click_button "Post", exact: true

      assert_field "Add your comment", with: ""
      assert_equal 735_000, Comment.find_by!(content: "Corrected timestamped draft").timestamp
    end
  end

  test "posting at the episode start is explicit when playback is unavailable" do
    with_episode do
      play_at(nil)
      fill_in "Add your comment", with: "Draft without playback"
      assert_position "Playback position unavailable"
      assert_no_button "Post", exact: true
      click_button "Post at 00:00:00", exact: true

      assert_field "Add your comment", with: ""
      assert_equal 0, Comment.find_by!(content: "Draft without playback").timestamp
    end
  end

  test "a draft started without playback captures the first valid position only" do
    with_episode do
      fill_in "Add your comment", with: "Draft before playback"
      assert_button "Post at 00:00:00", exact: true

      play_at(735_000)
      assert_position "00:12:15"
      assert_no_button "Post at 00:00:00", exact: true
      play_at(765_000)
      assert_position "00:12:15"
      click_button "Post", exact: true

      assert_field "Add your comment", with: ""
      assert_equal 735_000, Comment.find_by!(content: "Draft before playback").timestamp
    end
  end

  test "Turbo navigation destroys the previous embed and starts with no inherited position" do
    with_episode do
      play_at(735_000)
      assert_position "00:12:15"
      next_episode = "EpisodeFixture00000002"
      page.execute_script("Turbo.visit(arguments[0])", episode_path(next_episode))

      assert_selector "#embed-iframe [data-test-spotify-uri='spotify:episode:#{next_episode}']", visible: :all
      assert_equal 1, page.evaluate_script("window.destroyedSpotifyEmbeds")
      assert_position "Playback position unavailable"

      play_at(0)
      assert_position "00:00:00"
      assert_button "Post", exact: true
      assert_no_button "Post at 00:00:00", exact: true
    end
  end

  private

  def with_episode
    login_as users(:one), scope: :user
    page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
      window.destroyedSpotifyEmbeds = 0
      Object.defineProperty(window, "onSpotifyIframeApiReady", {
        configurable: true,
        set(callback) {
          queueMicrotask(() => callback({
            createController(mount, options, attach) {
              mount.dataset.testSpotifyUri = options.uri
              attach({
                addListener(event, listener) {
                  if (event === "playback_update") {
                    window.playAt = (position) => listener({ data: { position } })
                  }
                },
                destroy() {
                  mount.remove()
                  window.destroyedSpotifyEmbeds += 1
                }
              })
            }
          }))
        }
      })
    JS

    spotify = Object.new
    show = Struct.new(:id, :name).new("ExampleShow", "Example show")
    spotify.define_singleton_method(:find_episode) do |id|
      Struct.new(:id, :name, :uri, :external_urls, :show).new(
        id, "Example episode", "spotify:episode:#{id}", { "spotify" => "https://open.spotify.com/episode/#{id}" }, show
      )
    end

    stub_spotify_api(find_episode: spotify.method(:find_episode)) do
      visit episode_path(comments(:one).episode)
      assert_selector "#embed-iframe [data-test-spotify-uri]", visible: :all
      yield
    end
  end

  def play_at(position)
    page.execute_script("window.playAt(arguments[0])", position)
  end

  def assert_position(time)
    assert_selector "#comment-form [data-spotify-target='timestampLabel']", exact_text: time
  end
end
