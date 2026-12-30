class ApplicationController < ActionController::Base
  include Pagy::Backend
  before_action :add_home_breadcrumb

  rescue_from SpotifyApi::Catalog::Unavailable, with: :spotify_unavailable
  rescue_from SpotifyApi::Catalog::NotFound, with: :spotify_not_found
  rescue_from SpotifyApi::Catalog::TimedOut, with: :spotify_timed_out
  rescue_from SpotifyApi::Catalog::RateLimited, with: :spotify_rate_limited

  def index; end

  private

  def add_home_breadcrumb
    add_breadcrumb "Home", root_path
  end

  def add_search_to_breadcrumb
    add_breadcrumb "Search", podcasts_search_path(query: catalog_query)
  end

  def catalog_query
    query = params[:query]
    query.presence if query.is_a?(String)
  end

  def spotify_unavailable(error)
    logger.warn("Spotify catalog unavailable: #{error.message}")
    render_catalog_error("Spotify is temporarily unavailable. Please try again in a moment.", status: :service_unavailable)
  end

  def spotify_not_found
    render_catalog_error("This podcast or episode is unavailable on Spotify.", status: :not_found)
  end

  def spotify_timed_out(error)
    logger.warn("Spotify catalog timed out: #{error.message}")
    render_catalog_error("Spotify took too long to respond. Please try again in a moment.", status: :gateway_timeout)
  end

  def spotify_rate_limited(error)
    wait_message = if error.retry_after
      response.set_header("Retry-After", error.retry_after.to_s)
      "Wait #{helpers.pluralize(error.retry_after, "second")} before trying again."
    else
      "Please try again in a moment."
    end
    render_catalog_error("Spotify is limiting catalog requests. #{wait_message}", status: :too_many_requests)
  end

  def render_catalog_error(message, status:, back_path: nil, back_label: "Back to podcast search")
    back_path ||= podcasts_search_path(query: catalog_query, edit: (1 if catalog_query))
    render "application/catalog_error", status: status, locals: { message: message, back_path: back_path, back_label: back_label }
  end
end
