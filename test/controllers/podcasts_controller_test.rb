require "test_helper"

class PodcastsControllerTest < ActionDispatch::IntegrationTest
  test "home offers sign in and search requires authentication" do
    get root_path
    assert_response :success
    assert_select "a[href=?]", new_user_session_path
    get podcasts_search_path
    assert_redirected_to new_user_session_path
  end

  test "members can open search without Spotify credentials" do
    sign_in users(:one)
    get podcasts_search_path
    assert_response :success
    assert_select "input[name=query]"
  end

  test "show requires authentication" do
    get podcasts_show_path("show")
    assert_redirected_to new_user_session_path
  end

  test "members can recover from a catalog failure and open an episode" do
    catalog = Object.new
    show = SpotifyApi::Catalog::Show.new(id: "show", name: "Example Show", description: "A show",
                                         images: [], external_urls: {}, total_episodes: 1)
    episode = SpotifyApi::Catalog::Episode.new(id: "episode", name: "Example Episode", description: "An episode",
                                                release_date: "2026-12-29", uri: "spotify:episode:episode",
                                                external_urls: { "spotify" => "https://open.spotify.com/episode/episode" }, show: show)
    catalog.define_singleton_method(:search_shows) do |query, offset:, limit:|
      raise SpotifyApi::Catalog::Unavailable if query == "offline"

      SpotifyApi::Catalog::SearchResults.new(items: [show], total: 1)
    end
    catalog.define_singleton_method(:find_show) { |id| show }
    catalog.define_singleton_method(:show_episodes) { |id, offset:, limit:| [episode] }
    catalog.define_singleton_method(:find_episode) do |id|
      raise SpotifyApi::Catalog::NotFound if id == "missing"

      episode
    end

    stub_const(SpotifyApi, :CATALOG, catalog) do
      sign_in users(:one)
      get podcasts_search_path, params: { query: "offline" }
      assert_response :service_unavailable
      assert_select "[role=alert]", text: /temporarily unavailable/
      assert_select "a[href=?]", podcasts_search_path

      get podcasts_search_path, params: { query: "example" }
      assert_response :success
      assert_select "a[href=?]", podcasts_show_path("show"), text: "View"

      get podcasts_show_path("show")
      assert_response :success
      assert_select "a[href=?]", episode_path("episode"), text: "Chat"

      get episode_path("episode")
      assert_response :success
      assert_select "a", text: "Listen on Spotify"

      get episode_path("missing")
      assert_response :not_found
      assert_select "[role=alert]", text: /unavailable on Spotify/
    end
  end
end
