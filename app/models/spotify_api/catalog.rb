# frozen_string_literal: true

require "base64"
require "json"
require "net/http"
require "timeout"
require "uri"

class SpotifyApi
  class Catalog
    class Unavailable < StandardError
      def initialize(reason = "unexpected response")
        super
      end
    end
    class NotFound < StandardError; end
    class TimedOut < Unavailable; end

    class RateLimited < Unavailable
      attr_reader :retry_after

      def initialize(retry_after)
        super()
        @retry_after = retry_after
      end
    end

    Show = Data.define(:id, :name, :description, :images, :external_urls, :total_episodes)
    Episode = Data.define(:id, :name, :description, :release_date, :uri, :external_urls, :show)
    SearchResults = Data.define(:items, :total)

    BASE_URL = "https://api.spotify.com/v1/"
    IO_TIMEOUT = 3
    REQUEST_DEADLINE = 8
    TOKEN_REFRESH_MARGIN = 60
    Token = Data.define(:value, :expires_at)
    private_constant :Token

    def initialize(client_id: ENV["SPOTIFY_ID"], client_secret: ENV["SPOTIFY_SECRET"])
      @client_id = client_id
      @client_secret = client_secret
      @token_lock = Mutex.new
    end

    def search_shows(query, offset:, limit:)
      page = get("search", q: query, type: "show", offset: offset, limit: limit)["shows"]
      raise Unavailable unless page.is_a?(Hash)

      SearchResults.new(items: items(page).map { |item| show(item) }, total: count(page["total"]))
    end

    def find_show(id)
      data = get("shows/#{URI.encode_www_form_component(id)}")
      count(data["total_episodes"])
      show(data)
    end

    def show_episodes(id, offset:, limit:)
      page = get("shows/#{URI.encode_www_form_component(id)}/episodes", offset: offset, limit: limit)
      items(page).map { |item| episode(item) }
    end

    def find_episode(id)
      data = get("episodes/#{URI.encode_www_form_component(id)}")
      parent_show = show(data["show"]) if data["show"].present?
      episode(data, show: parent_show)
    end

    private

    def get(path, **params)
      Timeout.timeout(REQUEST_DEADLINE) do
        uri = URI(BASE_URL + path)
        uri.query = URI.encode_www_form(params.merge(market: "US"))
        token = access_token
        response = request(uri, Net::HTTP::Get.new(uri, "Authorization" => "Bearer #{token.value}"))

        if response.is_a?(Net::HTTPUnauthorized)
          @token_lock.synchronize { @token = nil if @token.equal?(token) }
        end
        raise NotFound if response.is_a?(Net::HTTPNotFound)

        json(response)
      end
    rescue Timeout::Error => error
      raise TimedOut, error.class.name, cause: nil
    rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::ProtocolError => error
      raise Unavailable, error.class.name, cause: nil
    end

    def access_token
      @token_lock.synchronize do
        now = monotonic_now
        return @token if @token && @token.expires_at > now
        raise Unavailable, "credentials missing" if @client_id.blank? || @client_secret.blank?

        uri = URI(ACCOUNT_URL)
        token_request = Net::HTTP::Post.new(uri)
        token_request.basic_auth(@client_id, @client_secret)
        token_request.set_form_data("grant_type" => "client_credentials")
        payload = json(request(uri, token_request))
        value = payload["access_token"]
        expires_in = payload["expires_in"]
        raise Unavailable unless value.is_a?(String) && value.present? && expires_in.is_a?(Integer) && expires_in.positive?

        @token = Token.new(value: value, expires_at: now + expires_in - [TOKEN_REFRESH_MARGIN, expires_in / 2].min)
      end
    end

    def monotonic_now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def request(uri, message)
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: IO_TIMEOUT,
                      read_timeout: IO_TIMEOUT, write_timeout: IO_TIMEOUT, max_retries: 0) do |http|
        http.request(message)
      end
    end

    def json(response)
      if response.is_a?(Net::HTTPTooManyRequests)
        retry_after = Integer(response["Retry-After"], 10, exception: false)
        retry_after = nil unless retry_after&.positive?
        raise RateLimited.new(retry_after)
      end
      raise Unavailable, "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      data = JSON.parse(response.body)
      raise Unavailable unless data.is_a?(Hash)

      data
    rescue JSON::ParserError, TypeError
      raise Unavailable, "invalid JSON", cause: nil
    end

    def items(page)
      entries = page["items"]
      raise Unavailable unless entries.is_a?(Array)

      entries.compact
    end

    def count(value)
      raise Unavailable unless value.is_a?(Integer) && value >= 0

      value
    end

    def show(data)
      validate_item(data)
      images = data["images"] || []
      raise Unavailable unless images.is_a?(Array) && images.all?(Hash)

      Show.new(id: data["id"], name: data["name"], description: data["description"],
               images: images, external_urls: external_urls(data),
               total_episodes: data["total_episodes"])
    end

    def episode(data, show: nil)
      validate_item(data)
      uri = data["uri"]
      uri = nil unless uri.is_a?(String) && uri.present? && data["is_playable"] != false
      Episode.new(id: data["id"], name: data["name"], description: data["description"],
                  release_date: data["release_date"], uri: uri,
                  external_urls: external_urls(data), show: show)
    end

    def validate_item(data)
      raise Unavailable unless data.is_a?(Hash) && data["id"].is_a?(String) &&
                               data["id"].present? && data["name"].is_a?(String)
    end

    def external_urls(data)
      urls = data["external_urls"] || {}
      raise Unavailable unless urls.is_a?(Hash) && (urls["spotify"].nil? || urls["spotify"].is_a?(String))

      urls
    end
  end
end
