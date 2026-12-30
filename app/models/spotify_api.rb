# frozen_string_literal: true
class SpotifyApi
  ACCOUNT_URL = "https://accounts.spotify.com/api/token"
  CATALOG = Catalog.new
  private_constant :CATALOG

  def self.search_shows(query, offset = 0, limit = 10)
    CATALOG.search_shows(query, offset: offset, limit: limit)
  end

  def self.show_episodes(id, offset:, limit:)
    CATALOG.show_episodes(id, offset: offset, limit: limit)
  end

  def self.find_show(id)
    CATALOG.find_show(id)
  end

  def self.find_episode(id)
    CATALOG.find_episode(id)
  end
end
