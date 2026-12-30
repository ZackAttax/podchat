require_relative "discussion_browser_test_case"

class DiscussionRecoveryTest < DiscussionBrowserTestCase

  EPISODE = "EpisodeFixture00000002"
  OTHER_EPISODE = "EpisodeFixture00000003"

  test "two reconnects recover ordered comments, counts, and replies while keeping drafts and the player" do
    with_catalog do
      poster = open_episode(users(:one))
      first, second, last = using_session(poster) do
        [post_comment("First", 1_000), post_comment("Second", 3_000), post_comment("Last", 5_000)]
      end
      observer = open_episode(users(:two))

      using_session(observer) do
        expand(first)
        fill_in "Add your reply", with: "Unsent reply"
        assert_selector "#embed-iframe iframe"
        execute_script("window.playAt(735000)")
        fill_in "Add your comment", with: "Unsent comment"
        execute_script(<<~JS)
          window.originalPlayer = document.querySelector("#embed-iframe iframe")
          window.originalCommentDraft = document.querySelector("#comment_content")
          window.originalReplyDraft = document.querySelector("[data-expanded-comment-id]").nextElementSibling.querySelector("textarea")
        JS
        assert_discussion_order([first, second, last])
        watch_snapshots
        disconnect_cable
      end

      earliest, middle, tied = using_session(poster) do
        entries = [post_comment("Missed earliest", 500), post_comment("Missed middle", 2_000), post_comment("Missed tie", 3_000)]
        expand(first)
        post_reply(first, "Missed expanded reply")
        expand(second)
        post_reply(second, "Missed collapsed reply")
        entries
      end

      using_session(observer) do
        assert_discussion_order([first, second, last])
        pause_next_snapshot
        reconnect_cable
        assert_selector "html[data-snapshot-paused]"
      end

      overlap, live = using_session(poster) do
        entries = [post_comment("Live after a missing predecessor", 2_500), post_comment("Live after the last comment", 5_500)]
        post_reply(first, "Overlapping live reply")
        entries
      end

      expected = [earliest, first, middle, overlap, second, tied, last, live]
      using_session(observer) do
        assert_text "Live after a missing predecessor"
        assert_text "Live after the last comment"
        execute_script("window.releaseSnapshot()")
        assert_discussion_order(expected)
        assert_selector "##{first.replies_list_id}-list > li", text: "Missed expanded reply", count: 1
        assert_selector "##{first.replies_list_id}-list > li", text: "Overlapping live reply", count: 1
        assert_selector "#comment-#{second.id}-link-to-replies", text: "1 Reply"
        assert_preserved_drafts_and_player(first)
        disconnect_cable
      end

      newest = using_session(poster) do
        entry = post_comment("Missed on the second disconnect", 6_000)
        post_reply(second, "Another collapsed reply")
        entry
      end
      expected << newest

      using_session(observer) do
        reconnect_cable
        assert_discussion_order(expected)
        assert_selector "#comment-#{second.id}-link-to-replies", text: "2 Replies"
        assert_preserved_drafts_and_player(first)
        reply_ids = all("##{first.replies_list_id}-list > li").map { |item| item[:id] }

        refresh
        assert_discussion_order(expected)
        assert_selector "#comment-#{second.id}-link-to-replies", text: "2 Replies"
        expand(first)
        assert_equal reply_ids, all("##{first.replies_list_id}-list > li").map { |item| item[:id] }
      end
    end
  end

  test "a delayed snapshot is canceled when navigating to a different episode" do
    first = Comment.create!(user: users(:one), episode: EPISODE, timestamp: 1_000, content: "Old episode comment")
    other = Comment.create!(user: users(:one), episode: OTHER_EPISODE, timestamp: 2_000, content: "New episode comment")

    with_catalog do
      observer = open_episode(users(:two))
      using_session(observer) do
        assert_discussion_order([first])
        watch_snapshots
        disconnect_cable
        pause_next_snapshot
        reconnect_cable
        assert_selector "html[data-snapshot-paused]"
        execute_script("window.oldDiscussionStream = document.querySelector('turbo-cable-stream-source')")

        execute_script("Turbo.visit(arguments[0])", episode_path(OTHER_EPISODE))
        assert_current_path episode_path(OTHER_EPISODE)
        assert_discussion_order([other])
        assert evaluate_script("window.pausedSnapshotSignal.aborted")
        assert evaluate_script("!window.oldDiscussionStream.isConnected && !window.oldDiscussionStream.hasAttribute('connected')")
        execute_script("window.releaseSnapshot()")
        assert_no_selector "html[data-snapshot-paused]"
        assert_discussion_order([other])
        assert_no_text "Old episode comment"
      end
    end
  end

  test "recovery backs off after server and network failures and eventually catches up" do
    with_catalog do
      observer = open_episode(users(:two))
      using_session(observer) do
        disconnect_cable
        comment = Comment.create!(user: users(:one), episode: EPISODE, timestamp: 1_000, content: "Missed comment")

        execute_script(<<~JS)
          const fetchSnapshot = window.fetch.bind(window)
          const schedule = window.setTimeout.bind(window)
          const retryDelays = []
          let attempts = 0
          let waitingForRetry = false

          window.fetch = (input, options) => {
            if (!new URL(input instanceof Request ? input.url : input, location.origin).pathname.endsWith("/discussion") || ++attempts > 7) {
              return fetchSnapshot(input, options)
            }

            waitingForRetry = true
            return attempts === 2 ? Promise.reject(new TypeError("Connection lost")) :
              Promise.resolve(new Response(null, { status: 503 }))
          }

          window.setTimeout = (callback, delay, ...args) => {
            if (!waitingForRetry) return schedule(callback, delay, ...args)

            waitingForRetry = false
            retryDelays.push(delay)
            document.documentElement.dataset.retryCount = retryDelays.length
            window.runRecoveryRetry = callback
          }

          window.retryDelays = retryDelays
        JS
        reconnect_cable

        1.upto(7) do |retry_number|
          assert_selector "html[data-retry-count='#{retry_number}']"
          execute_script("window.runRecoveryRetry()")
        end

        assert_discussion_order([comment])
        assert_equal [1_000, 2_000, 4_000, 8_000, 16_000, 30_000, 30_000], evaluate_script("window.retryDelays")
      end
    end
  end

  test "leaving the discussion to sign out cancels pending recovery and unsubscribes" do
    with_catalog do
      observer = open_episode(users(:two))
      using_session(observer) do
        watch_snapshots
        disconnect_cable
        pause_next_snapshot
        reconnect_cable
        assert_selector "html[data-snapshot-paused]"
        execute_script("window.oldDiscussionStream = document.querySelector('turbo-cable-stream-source')")

        execute_script("Turbo.visit(arguments[0])", root_path)
        assert_current_path root_path
        assert evaluate_script("window.pausedSnapshotSignal.aborted")
        assert evaluate_script("!window.oldDiscussionStream.isConnected && !window.oldDiscussionStream.hasAttribute('connected')")
        click_button "Log out"
        assert_link "Sign in"

        visit episode_path(EPISODE)
        assert_current_path new_user_session_path
        assert_no_selector "turbo-cable-stream-source"
      end
    end
  end

  test "a delayed live insertion preserves the recovered comment's reply draft" do
    with_catalog do
      observer = open_episode(users(:two))
      using_session(observer) do
        disconnect_cable
        first = Comment.create!(user: users(:one), episode: EPISODE, timestamp: 1_000, content: "Recovered first")
        second = Comment.create!(user: users(:one), episode: EPISODE, timestamp: 2_000, content: "Recovered second")
        reconnect_cable
        assert_discussion_order([first, second])

        [first, second].each do |comment|
          expand(comment)
          form = "##{comment.replies_list_id} form"
          within(form) { fill_in "Add your reply", with: "Keep this draft" }
          execute_script("window.recoveredReplyForm = document.querySelector(arguments[0])", form)

          html = ApplicationController.render(CommentComponent.new(comment: comment), layout: false)
          stream = if comment == first
            ApplicationController.helpers.turbo_stream.prepend("comment-list", html)
          else
            ApplicationController.helpers.turbo_stream.after(first.list_id, html)
          end

          execute_script(<<~JS, stream.to_s)
            document.addEventListener("turbo:before-stream-render", (event) => {
              const render = event.detail.render
              event.detail.render = async (stream) => {
                await render(stream)
                document.documentElement.dataset.delayedInsertionRendered = "true"
              }
            }, { once: true })
            delete document.documentElement.dataset.delayedInsertionRendered
            Turbo.renderStreamMessage(arguments[0])
          JS

          assert_selector "html[data-delayed-insertion-rendered]"
          assert_discussion_order([first, second])
          assert evaluate_script("window.recoveredReplyForm === document.querySelector(arguments[0])", form)
          within(form) { assert_field "Add your reply", with: "Keep this draft" }
        end
      end
    end
  end

  test "a delayed reply insertion keeps recovered replies in ID order" do
    comment = Comment.create!(user: users(:one), episode: EPISODE, timestamp: 1_000, content: "Thread")

    with_catalog do
      observer = open_episode(users(:two))
      using_session(observer) do
        expand(comment)
        disconnect_cable
        first = comment.replies.create!(user: users(:one), content: "First reply")
        second = comment.replies.create!(user: users(:one), content: "Second reply")
        reconnect_cable
        list = "##{comment.replies_list_id}-list"
        assert_selector "#{list} > li", count: 2

        html = ApplicationController.render(ReplyComponent.new(reply: first), layout: false)
        stream = ApplicationController.helpers.turbo_stream.append("#{comment.replies_list_id}-list", html)
        execute_script(<<~JS, stream.to_s)
          document.addEventListener("turbo:before-stream-render", (event) => {
            const render = event.detail.render
            event.detail.render = async (stream) => {
              await render(stream)
              document.documentElement.dataset.delayedReplyRendered = "true"
            }
          }, { once: true })
          Turbo.renderStreamMessage(arguments[0])
        JS

        assert_selector "html[data-delayed-reply-rendered]"
        assert_equal [first, second].map { |reply| reply.id.to_s }, all("#{list} > li").map { |item| item[:id] }
      end
    end
  end

  test "an earlier live reply inserts ahead of a newer reply that arrived first" do
    comment = Comment.create!(user: users(:one), episode: EPISODE, timestamp: 1_000, content: "Thread")
    list_id = "#{comment.replies_list_id}-list"

    with_catalog do
      observer = open_episode(users(:two))
      using_session(observer) do
        expand(comment)
        execute_script(<<~JS, list_id)
          const listId = arguments[0]
          document.addEventListener("turbo:before-stream-render", function holdReply(event) {
            if (event.target.action !== "append" || event.target.target !== listId) return

            document.removeEventListener("turbo:before-stream-render", holdReply, true)
            event.preventDefault()
            window.heldReply = event.target.outerHTML
          }, true)
        JS

        first = comment.replies.create!(user: users(:one), content: "First reply")
        second = comment.replies.create!(user: users(:one), content: "Second reply")
        assert_selector "##{list_id} > li", text: "Second reply", count: 1
        assert_no_text "First reply"
        execute_script("Turbo.renderStreamMessage(window.heldReply)")
        assert_selector "##{list_id} > li", count: 2
        assert_equal [first, second].map { |reply| reply.id.to_s }, all("##{list_id} > li").map { |item| item[:id] }
      end
    end
  end

  private

  def with_catalog
    spotify = Object.new
    show = Struct.new(:id, :name).new("ExampleShow", "Example show")
    episode = Struct.new(:id, :name, :uri, :external_urls, :show)
    spotify.define_singleton_method(:find_episode) do |id|
      episode.new(id, "Example episode", "spotify:episode:#{id}", { "spotify" => "https://open.spotify.com/episode/#{id}" }, show)
    end
    stub_spotify_api(find_episode: spotify.method(:find_episode)) { yield }
  end

  def open_episode(user)
    open_discussion(user, EPISODE) do |browser|
      browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
        Object.defineProperty(window, "onSpotifyIframeApiReady", {
          configurable: true,
          set(ready) {
            queueMicrotask(() => ready({
              createController(element, options, attach) {
                const player = document.createElement("iframe")
                element.append(player)
                const listeners = {}
                attach({
                  _listeners: listeners,
                  addListener(event, listener) {
                    (listeners[event] ||= []).push(listener)
                  }
                })
                window.playAt = (position) => {
                  player.dataset.position = position
                  for (const listener of listeners.playback_update || []) listener({ data: { position } })
                }
              }
            }))
          }
        })
      JS
    end
  end

  def disconnect_cable
    execute_script("document.querySelector('turbo-cable-stream-source').subscription.consumer.disconnect()")
    assert_turbo_cable_stream_source connected: false
  end

  def reconnect_cable
    execute_script("document.querySelector('turbo-cable-stream-source').subscription.consumer.connect()")
    assert_turbo_cable_stream_source connected: true
  end

  def watch_snapshots
    execute_script(<<~JS)
      const fetch = window.fetch.bind(window)
      window.fetch = async (input, options) => {
        const response = await fetch(input, options)
        const address = new URL(input instanceof Request ? input.url : input, location.origin)
        if (!window.pauseSnapshot || !address.pathname.endsWith("/discussion")) return response

        window.pauseSnapshot = false
        window.pausedSnapshotSignal = options.signal
        document.documentElement.dataset.snapshotPaused = "true"
        return new Promise((resolve) => {
          window.releaseSnapshot = () => {
            delete document.documentElement.dataset.snapshotPaused
            resolve(response)
          }
        })
      }
    JS
  end

  def pause_next_snapshot
    execute_script("window.pauseSnapshot = true")
  end

  def post_comment(text, position)
    execute_script("window.playAt(arguments[0])", position)
    fill_in "Add your comment", with: text
    within("#comment-form") { click_button "Post" }
    assert_selector "#comment-list > li", text: text
    assert_field "Add your comment", with: ""
    Comment.find_by!(content: text)
  end

  def expand(comment)
    find("#comment-#{comment.id}-link-to-replies").click
    assert_selector "##{comment.replies_list_id}-list"
  end

  def post_reply(comment, text)
    within("##{comment.replies_list_id}") do
      fill_in "Add your reply", with: text
      click_button "Post"
      assert_field "Add your reply", with: ""
    end
    assert_selector "##{comment.replies_list_id}-list > li", text: text, count: 1
  end

  def assert_discussion_order(expected)
    assert_selector "#comment-list > li", count: expected.length
    assert_equal expected.map(&:list_id), all("#comment-list > li").map { |item| item[:id] }
  end

  def assert_preserved_drafts_and_player(comment)
    assert_field "Add your comment", with: "Unsent comment"
    assert_field "comment_timestamp", type: "hidden", with: "735000"
    within("##{comment.replies_list_id}") { assert_field "Add your reply", with: "Unsent reply" }
    assert evaluate_script("window.originalPlayer === document.querySelector('#embed-iframe iframe')")
    assert_equal "735000", evaluate_script("window.originalPlayer.dataset.position")
    assert evaluate_script("window.originalCommentDraft === document.querySelector('#comment_content')")
    assert evaluate_script("window.originalReplyDraft === document.querySelector('[data-expanded-comment-id]').nextElementSibling.querySelector('textarea')")
  end
end
