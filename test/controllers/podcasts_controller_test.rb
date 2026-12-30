require "test_helper"

class PodcastsControllerTest < ActionDispatch::IntegrationTest
  Catalog = SpotifyApi::Catalog

  class RecordingCatalog
    attr_reader :calls

    def initialize(responses)
      @responses = responses
      @calls = []
    end

    def search_shows(query, offset, limit)
      record(:search, query, offset, limit)
    end

    def find_show(id)
      record(:show, id)
    end

    def show_episodes(id, offset:, limit:)
      record(:episodes, id, offset, limit)
    end

    def find_episode(id)
      record(:episode, id)
    end

    private

    def record(operation, *args)
      @calls << [operation, *args]
      @responses.fetch(operation).call(*args)
    end
  end

  test "home offers sign in and search requires authentication" do
    get root_path
    assert_response :success
    assert_select "a[href=?]", new_user_session_path
    get podcasts_search_path
    assert_redirected_to new_user_session_path
  end

  test "show requires authentication" do
    get podcasts_show_path("show")
    assert_redirected_to new_user_session_path
  end

  test "empty search forms skip Spotify and searches with no matches show an empty state" do
    with_catalog(search: ->(*) { Catalog::SearchResults.new(items: [], total: 0) }) do |calls|
      get podcasts_search_path
      assert_response :success
      assert_select "input[name=query]"

      get podcasts_search_path, params: { query: "  " }
      assert_response :success
      assert_empty calls

      get podcasts_search_path, params: { query: "No matches" }
      assert_response :success
      assert_select "p", text: "No podcasts found on this page."
      assert_select "nav.pagy-nav", count: 0
      assert_equal [[:search, "No matches", 0, 10]], calls
    end
  end

  test "one result request supplies both items and pagination while preserving the search term" do
    term = "Science & cafés"
    show = catalog_show
    with_catalog(search: ->(*) { Catalog::SearchResults.new(items: [show], total: 25) }) do |calls|
      get podcasts_search_path, params: { query: term, page: 2, items: 50 }
      assert_response :success
      assert_select "input[name=query][value=?]", term
      assert_select "span", text: "No artwork"
      assert_select "a[href=?]", podcasts_show_path(show.id, query: term), text: "View"
      assert_includes pagination_queries, { "query" => term, "page" => "3" }
      assert_equal [[:search, term, 10, 10]], calls
    end
  end

  test "search stops at the last supported provider offset" do
    with_catalog(search: ->(*) { Catalog::SearchResults.new(items: [catalog_show], total: 1_200) }) do |calls|
      get podcasts_search_path, params: { query: "history", page: 100 }
      assert_response :success
      refute_includes pagination_queries.map { |query| query["page"] }, "101"

      get podcasts_search_path, params: { query: "history", page: 101 }
      assert_response :not_found
      assert_select "a[href=?]", podcasts_search_path(query: "history"), text: "Back to page 1"
      assert_equal [[:search, "history", 990, 10]], calls
    end
  end

  test "search uses the returned total to reject an out of range results page" do
    with_catalog(search: ->(*) { Catalog::SearchResults.new(items: [], total: 12) }) do |calls|
      get podcasts_search_path, params: { query: "history", page: 3 }
      assert_response :not_found
      assert_select "[role=alert]", text: /outside the available results/
      assert_select "a[href=?]", podcasts_search_path(query: "history"), text: "Back to page 1"
      assert_equal [[:search, "history", 20, 10]], calls
    end
  end

  test "malformed pages and overlong terms get actionable feedback without a provider call" do
    with_catalog do |calls|
      ["0", "-1", "word", "1.5", ["1"]].each do |page|
        get podcasts_search_path, params: { query: "history", page: page }
        assert_response :bad_request
        assert_select "a[href=?]", podcasts_search_path(query: "history"), text: "Back to page 1"

        get podcasts_show_path("show"), params: { query: "history", page: page }
        assert_response :bad_request
        assert_select "a[href=?]", podcasts_show_path("show", query: "history"), text: "Back to page 1"
      end

      term = "x" * 251
      get podcasts_search_path, params: { query: term }
      assert_response :bad_request
      assert_select "[role=alert]", text: /250 characters/
      assert_select "input[name=query][value=?]", term
      assert_empty calls
    end
  end

  test "episodes use the show total for valid and out of range pages" do
    show = catalog_show(total: 41, images: [{ "url" => "" }])
    episode = catalog_episode(show: show)
    with_catalog(show: ->(*) { show }, episodes: ->(*) { [episode] }) do |calls|
      get podcasts_show_path(show.id), params: { query: "history", page: 3 }
      assert_response :success
      assert_select "span", text: "No artwork"
      assert_select "td", text: "Unknown"
      assert_select "a[href=?]", episode_path(episode.id, query: "history"), text: "Chat"
      assert_includes pagination_queries, { "query" => "history", "page" => "2" }

      get podcasts_show_path(show.id), params: { query: "history", page: 4 }
      assert_response :not_found
      assert_select "a[href=?]", podcasts_show_path(show.id, query: "history"), text: "Back to page 1"
      assert_equal [[:show, show.id], [:episodes, show.id, 40, 20], [:show, show.id]], calls
    end
  end

  test "empty shows have no episode request" do
    show = catalog_show(total: 0)
    with_catalog(show: ->(*) { show }) do |calls|
      get podcasts_show_path(show.id)
      assert_response :success
      assert_select "p", text: "No episodes available on this page."
      assert_select "nav.pagy-nav", count: 0
      assert_equal [[:show, show.id]], calls
    end
  end

  test "a signed-in listener can search, browse, and discuss an episode with incomplete metadata" do
    term = "science"
    show = catalog_show
    episode = catalog_episode(show: nil)
    search = ->(*) { Catalog::SearchResults.new(items: [show], total: 1) }
    lookup = lambda do |id|
      raise Catalog::NotFound if id == "missing"

      episode
    end
    with_catalog(search: search, show: ->(*) { show }, episodes: ->(*) { [episode] }, episode: lookup) do |calls|
      get podcasts_search_path, params: { query: term }
      assert_response :success
      assert_select "a[href=?]", podcasts_show_path(show.id, query: term), text: "View"

      get podcasts_show_path(show.id), params: { query: term }
      assert_response :success
      assert_select "a[href=?]", episode_path(episode.id, query: term), text: "Chat"

      get episode_path(episode.id), params: { query: term }
      assert_response :success
      assert_select "p", text: "Spotify playback is unavailable for this episode."
      assert_select "#embed-iframe", count: 0
      assert_select "#comment-form form button:not([disabled])", text: "Post at 00:00:00"
      assert_select "#comment-list p", text: comments(:one).content

      get episode_path("missing"), params: { query: term }
      assert_response :not_found
      assert_select "[role=alert]", text: /unavailable on Spotify/
      assert_select "a[href=?]", podcasts_search_path(query: term, edit: 1), text: "Back to podcast search"
      assert_equal [[:search, term, 0, 10], [:show, show.id], [:episodes, show.id, 0, 20],
                    [:episode, episode.id], [:episode, "missing"]], calls
    end
  end

  test "Spotify failures preserve the search term on a return to the form" do
    search = lambda do |query, *|
      case query
      when "slow" then raise Catalog::TimedOut
      when "offline" then raise Catalog::Unavailable
      else raise Catalog::RateLimited.new(25)
      end
    end
    with_catalog(search: search) do |calls|
      get podcasts_search_path, params: { query: "slow" }
      assert_response :gateway_timeout
      assert_select "[role=alert]", text: /too long to respond/
      assert_select "a[href=?]", podcasts_search_path(query: "slow", edit: 1), text: "Back to podcast search"

      get podcasts_search_path, params: { query: "Science & cafés" }
      assert_response :too_many_requests
      assert_equal "25", response.headers["Retry-After"]
      assert_select "[role=alert]", text: /Wait 25 seconds/
      assert_select "a[href=?]", podcasts_search_path(query: "Science & cafés", edit: 1), text: "Back to podcast search"

      get podcasts_search_path, params: { query: "Science & cafés", edit: 1 }
      assert_response :success
      assert_select "input[name=query][value=?]", "Science & cafés"
      get podcasts_search_path, params: { query: "offline" }
      assert_response :service_unavailable
      assert_select "[role=alert]", text: /temporarily unavailable/
      assert_select "a[href=?]", podcasts_search_path(query: "offline", edit: 1), text: "Back to podcast search"
      assert_equal [[:search, "slow", 0, 10], [:search, "Science & cafés", 0, 10], [:search, "offline", 0, 10]], calls
    end
  end

  private

  def with_catalog(**responses)
    sign_in users(:one)
    catalog = RecordingCatalog.new(responses)
    methods = %i[search_shows find_show show_episodes find_episode].to_h { |name| [name, catalog.method(name)] }
    stub_spotify_api(**methods) { yield catalog.calls }
  end

  def catalog_show(total: 1, images: [])
    Catalog::Show.new(id: "show", name: "Example Show", description: nil, images: images, external_urls: {}, total_episodes: total)
  end

  def catalog_episode(show:)
    Catalog::Episode.new(id: comments(:one).episode, name: "Example Episode", description: nil,
                         release_date: nil, uri: nil, external_urls: {}, show: show)
  end

  def pagination_queries
    assert_select("nav.pagy-nav a[href]").map do |link|
      URI.decode_www_form(URI.parse(link["href"]).query.to_s).to_h
    end
  end
end
