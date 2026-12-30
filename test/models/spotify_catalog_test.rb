require "test_helper"

class SpotifyCatalogTest < ActiveSupport::TestCase
  Catalog = SpotifyApi::Catalog

  class StubCatalog < Catalog
    attr_accessor :now

    def initialize(&transport)
      super(client_id: "test-client", client_secret: "test-secret")
      @transport = transport
      @now = 0
    end

    private

    def monotonic_now
      now
    end

    def request(uri, message)
      @transport.call(uri, message)
    end
  end

  test "overlapping lookups keep their response types even when another lookup times out" do
    started = Queue.new
    release = Queue.new
    token_requests = Queue.new
    show = { id: "show", name: "Example Show", total_episodes: 7 }
    catalog = StubCatalog.new do |uri, request|
      if request.is_a?(Net::HTTP::Post)
        token_requests << URI.decode_www_form(request.body).to_h
        next response(Net::HTTPOK, access_token: "test-token", expires_in: 3600)
      end

      started << uri
      release.pop(timeout: 5) or raise "The catalog test did not release the request"

      case uri.path
      when "/v1/shows/failed" then raise Net::ReadTimeout
      when "/v1/search" then response(Net::HTTPOK, shows: { items: [show], total: 18 })
      when "/v1/episodes/episode" then response(Net::HTTPOK, id: "episode", name: "Episode", show: show)
      when "/v1/shows/show" then response(Net::HTTPOK, show)
      when "/v1/shows/show/episodes" then response(Net::HTTPOK, items: [{ id: "episode", name: "Episode" }])
      else raise "Unexpected catalog path #{uri.path}"
      end
    end

    assert_predicate token_requests, :empty?
    failed = Thread.new do
      catalog.find_show("failed")
    rescue Catalog::Unavailable => error
      error
    end
    search = Thread.new { catalog.search_shows("science & tech", offset: 10, limit: 10) }
    episode = Thread.new { catalog.find_episode("episode") }
    show_lookup = Thread.new { catalog.find_show("show") }
    episodes = Thread.new { catalog.show_episodes("show", offset: 0, limit: 20) }
    paths = 5.times.map { started.pop(timeout: 5) }
    assert_equal %w[/v1/episodes/episode /v1/search /v1/shows/failed /v1/shows/show /v1/shows/show/episodes],
                 paths.compact.map(&:path).sort
    search_uri = paths.find { |uri| uri.path == "/v1/search" }
    assert_equal({ "q" => "science & tech", "type" => "show", "offset" => "10", "limit" => "10", "market" => "US" },
                 URI.decode_www_form(search_uri.query).to_h)
    5.times { release << true }

    assert_instance_of Catalog::TimedOut, failed.value
    assert_equal "Net::ReadTimeout", failed.value.message
    assert_instance_of Catalog::SearchResults, search.value
    assert_instance_of Catalog::Show, search.value.items.first
    assert_equal 18, search.value.total
    assert_instance_of Catalog::Episode, episode.value
    assert_equal "Example Show", episode.value.show.name
    assert_instance_of Catalog::Show, show_lookup.value
    assert_equal 7, show_lookup.value.total_episodes
    assert_equal [Catalog::Episode], episodes.value.map(&:class)
    assert_equal ["episode"], episodes.value.map(&:id)

    release << true
    assert_instance_of Catalog::Show, catalog.find_show("show")
    assert_equal({ "grant_type" => "client_credentials" }, token_requests.pop(timeout: 0))
    assert_predicate token_requests, :empty?
  ensure
    5.times { release << true }
    [failed, search, episode, show_lookup, episodes].compact.each(&:join)
  end

  test "a bearer token is replaced shortly before Spotify expires it" do
    tokens = %w[first second]
    authorizations = []
    catalog = StubCatalog.new do |_uri, request|
      next response(Net::HTTPOK, access_token: tokens.shift, expires_in: 3600) if request.is_a?(Net::HTTP::Post)

      authorizations << request["Authorization"]
      response(Net::HTTPOK, id: "show", name: "Example Show", total_episodes: 1)
    end

    catalog.find_show("show")
    catalog.now = 3539
    catalog.find_show("show")
    catalog.now = 3541
    catalog.find_show("show")

    assert_equal ["Bearer first", "Bearer first", "Bearer second"], authorizations
  end

  test "a rejected bearer token is reacquired for the next lookup" do
    requests = []
    catalog = StubCatalog.new do |_uri, request|
      requests << request
      case requests.length
      when 1 then response(Net::HTTPOK, access_token: "first", expires_in: 3600)
      when 2 then response(Net::HTTPUnauthorized, {})
      when 3 then response(Net::HTTPOK, access_token: "second", expires_in: 3600)
      when 4 then response(Net::HTTPOK, id: "show", name: "Example Show", total_episodes: 3)
      end
    end

    assert_raises(Catalog::Unavailable) { catalog.find_show("show") }
    assert_equal "Example Show", catalog.find_show("show").name
    assert_equal "Bearer first", requests[1]["Authorization"]
    assert_equal "Bearer second", requests[3]["Authorization"]
  end

  test "malformed catalog metadata produces a controlled error without poisoning the next lookup" do
    show = { id: "show", name: "Example Show", total_episodes: 1 }
    payloads = [
      { access_token: "test-token", expires_in: 3600 },
      show.merge(images: ["unexpected"]),
      show.merge(external_urls: { spotify: { unexpected: "value" } }),
      show
    ]
    catalog = StubCatalog.new { |_uri, _request| response(Net::HTTPOK, payloads.shift) }

    assert_raises(Catalog::Unavailable) { catalog.find_show("show") }
    assert_raises(Catalog::Unavailable) { catalog.find_show("show") }
    assert_equal "Example Show", catalog.find_show("show").name
  end

  test "rate limiting returns the advertised retry delay without repeating the request" do
    requests = []
    throttled = response(Net::HTTPTooManyRequests, {})
    throttled["Retry-After"] = "25"
    catalog = StubCatalog.new do |uri, request|
      requests << uri.path
      if request.is_a?(Net::HTTP::Post)
        response(Net::HTTPOK, access_token: "test-token", expires_in: 3600)
      else
        throttled
      end
    end

    error = assert_raises(Catalog::RateLimited) { catalog.search_shows("example", offset: 0, limit: 10) }
    assert_equal 25, error.retry_after
    assert_equal ["/api/token", "/v1/search"], requests
  end

  test "restricted episodes can be read even when playback and show metadata are unavailable" do
    catalog = StubCatalog.new do |_uri, request|
      if request.is_a?(Net::HTTP::Post)
        response(Net::HTTPOK, access_token: "test-token", expires_in: 3600)
      else
        response(Net::HTTPOK, id: "episode", name: "Example Episode", is_playable: false, uri: "spotify:episode:episode")
      end
    end

    episode = catalog.find_episode("episode")
    assert_equal "episode", episode.id
    assert_nil episode.show
    assert_nil episode.uri
    assert_empty episode.external_urls
  end

  private

  def response(type, payload)
    type.new("1.1", "", "").tap do |message|
      message.define_singleton_method(:body) { payload.to_json }
    end
  end
end
