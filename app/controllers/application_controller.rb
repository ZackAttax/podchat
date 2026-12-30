class ApplicationController < ActionController::Base
  include Pagy::Backend
  before_action :add_home_breadcrumb

  rescue_from SpotifyApi::Catalog::Unavailable, with: :spotify_unavailable
  rescue_from SpotifyApi::Catalog::NotFound, with: :spotify_not_found

  def index; end

  private

  def add_home_breadcrumb
    add_breadcrumb "Home", root_path
  end

  def add_search_to_breadcrumb
    add_breadcrumb "Search", podcasts_search_path
  end

  def spotify_unavailable(error)
    logger.warn("Spotify catalog unavailable: #{error.message}")
    render "application/catalog_error", status: :service_unavailable,
           locals: { message: "Spotify is temporarily unavailable. Please try again in a moment." }
  end

  def spotify_not_found
    render "application/catalog_error", status: :not_found,
           locals: { message: "This podcast or episode is unavailable on Spotify." }
  end
end
