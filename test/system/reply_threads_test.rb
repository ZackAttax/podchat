require "application_system_test_case"

class ReplyThreadsTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  driven_by :selenium, using: :headless_chrome

  test "two open reply forms keep separate drafts through failure and repeated submission" do
    first, second = comments(:one, :two)
    episode_id = first.episode

    with_stubbed_episode(episode_id) do
      open_episode(:observer, users(:two), episode_id)
      open_episode(:poster, users(:one), episode_id)

      using_session(:poster) do
        [first, second].each do |comment|
          find("#comment-#{comment.id}-link-to-replies").click
          assert_selector "#{reply_form(comment)} form"
        end
        assert_distinct_form_ids(first, second)

        within(reply_form(first)) { fill_in "Add your reply", with: "Draft to keep" }
        within(reply_form(second)) do
          fill_in "Add your reply", with: "   "
          click_button "Post"
          assert_selector "[role='alert']", text: "Content can't be blank"
          assert_field "Add your reply", with: "   "
        end
        within(reply_form(first)) do
          assert_field "Add your reply", with: "Draft to keep"
          assert_no_selector "[role='alert']"
        end
        using_session(:observer) do
          assert_selector "#comment-#{second.id}-link-to-replies", text: "1 Reply"
        end

        ["First submitted reply", "Second submitted reply"].each_with_index do |content, index|
          within(reply_form(second)) do
            fill_in "Add your reply", with: content
            click_button "Post"
            assert_field "Add your reply", with: ""
            assert_no_selector "[role='alert']"
          end
          within(reply_form(first)) { assert_field "Add your reply", with: "Draft to keep" }
          assert_selector "##{second.replies_list_id}-list > li", text: content, count: 1
          assert_no_selector "##{first.replies_list_id}-list > li", text: content
          assert_distinct_form_ids(first, second)

          using_session(:observer) do
            assert_selector "#comment-#{second.id}-link-to-replies", text: "#{index + 2} Replies"
            assert_selector "#comment-#{first.id}-link-to-replies", text: "1 Reply"
          end
        end
      end
    end
  end

  test "a delayed reply count broadcast cannot lower the displayed count" do
    comment = comments(:one)
    listener = users(:two)
    count_id = "comment-#{comment.id}-link-to-replies"

    with_stubbed_episode(comment.episode) do
      open_episode(:observer, listener, comment.episode)

      using_session(:observer) do
        assert_selector "##{count_id}", exact_text: "1 Reply"
        page.execute_script(<<~JS, count_id)
          const targetId = arguments[0]
          document.addEventListener("turbo:before-stream-render", function delayCount(event) {
            if (event.target.target !== targetId) return

            event.preventDefault()
            window.delayedReplyCount = event.target.outerHTML
            document.removeEventListener("turbo:before-stream-render", delayCount)
          })
        JS

        comment.replies.create!(user: listener, content: "Earlier reply")
        comment.replies.create!(user: listener, content: "Later reply")

        assert_selector "##{count_id}", exact_text: "3 Replies"
        delayed_count = page.evaluate_script("window.delayedReplyCount")
        assert_includes delayed_count, "2 Replies"

        page.execute_script("Turbo.renderStreamMessage(arguments[0])", delayed_count)
        assert_no_selector "turbo-stream[target='#{count_id}']", visible: :all
        assert_selector "##{count_id}", exact_text: "3 Replies"
      end
    end
  end

  def after_teardown
    # Close the owned Chrome drivers before Capybara resets storage for every origin.
    @browser_drivers&.each(&:quit)
  ensure
    super
  end

  private

  def with_stubbed_episode(episode_id, &block)
    show = Struct.new(:id, :name).new("show", "Example Show")
    episode = Struct.new(:id, :name, :uri, :external_urls, :show)
                    .new(episode_id, "Example Episode", "spotify:episode:#{episode_id}",
                         { "spotify" => "https://open.spotify.com/episode/#{episode_id}" }, show)
    spotify = Object.new
    spotify.define_singleton_method(:find_episode) { |_id| episode }

    stub_const(SpotifyApi, :CATALOG, spotify, &block)
  end

  def open_episode(session, user, episode_id)
    using_session(session) do
      driver = page.driver
      (@browser_drivers ||= []) << driver
      driver.browser.execute_cdp("Network.enable")
      driver.browser.execute_cdp("Network.setBlockedURLs", urls: ["https://*"])

      sign_in user
      visit episode_path(episode_id)
      assert_turbo_cable_stream_source connected: true
    end
  end

  def reply_form(comment)
    "##{ActionView::RecordIdentifier.dom_id(comment, :reply_form)}"
  end

  def assert_distinct_form_ids(first, second)
    forms = [first, second].map { |comment| find("#{reply_form(comment)} form") }
    assert forms.all? { |form| form[:id].present? }
    refute_equal forms.first[:id], forms.last[:id]

    fields = forms.map do |form|
      field_id = form.find("textarea")[:id]
      assert field_id.present?
      assert_equal field_id, form.find("label")[:for]
      field_id
    end
    refute_equal(*fields)
  end
end
