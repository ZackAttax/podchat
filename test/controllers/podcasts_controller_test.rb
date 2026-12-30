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
    show = SpotifyApi::Catalog::Show.new(id: "show", name: "Example Show", description: "A show",
                                         images: [], external_urls: {}, total_episodes: 1)
    episode = SpotifyApi::Catalog::Episode.new(id: "episode", name: "Example Episode", description: "An episode",
                                                release_date: "2026-12-29", uri: "spotify:episode:episode",
                                                external_urls: { "spotify" => "https://open.spotify.com/episode/episode" }, show: show)
    stubs = {
      search_shows: lambda do |query, _offset = 0, _limit = 10|
        raise SpotifyApi::Catalog::Unavailable if query == "offline"

        SpotifyApi::Catalog::SearchResults.new(items: [show], total: 1)
      end,
      find_show: ->(_id) { show },
      show_episodes: ->(_id, offset:, limit:) { [episode] },
      find_episode: lambda do |id|
        raise SpotifyApi::Catalog::NotFound if id == "missing"

        episode
      end
    }
    originals = stubs.keys.to_h { |name| [name, SpotifyApi.method(name)] }
    stubs.each { |name, stub| SpotifyApi.define_singleton_method(name, &stub) }

    begin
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
    ensure
      originals.each { |name, original| SpotifyApi.define_singleton_method(name, original) }
    end
  end
end
