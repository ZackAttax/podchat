class PodcastsController < ApplicationController
  SEARCH_PAGE_SIZE = 10
  SEARCH_RESULT_LIMIT = 1_000
  SEARCH_TERM_LIMIT = 250
  EPISODE_PAGE_SIZE = 20

  before_action :authenticate_user!
  before_action :add_search_to_breadcrumb
  before_action :set_catalog_page, only: [:search, :show]

  rescue_from Pagy::OverflowError, with: :catalog_page_not_found

  def index
  end

  def show
    @query = catalog_query
    @podcast = SpotifyApi.find_show(params[:id])
    add_breadcrumb @podcast.name, podcasts_show_url(@podcast.id, query: @query)
    @pagy = catalog_pagination(@podcast.total_episodes, EPISODE_PAGE_SIZE)
    @episodes = if @pagy.count.zero?
      []
    else
      SpotifyApi.show_episodes(@podcast.id, offset: @pagy.offset, limit: @pagy.items)
    end
  end

  def search
    @query = catalog_query
    return if params[:edit] == "1"

    if params.key?(:query) && !params[:query].is_a?(String)
      @search_error = "Enter a search term."
    elsif @query && @query.length > SEARCH_TERM_LIMIT
      @search_error = "Use #{SEARCH_TERM_LIMIT} characters or fewer in your search."
    end
    return render :search, status: :bad_request if @search_error
    return if @query.blank?
    return catalog_page_not_found if @page > SEARCH_RESULT_LIMIT / SEARCH_PAGE_SIZE

    offset = (@page - 1) * SEARCH_PAGE_SIZE
    results = SpotifyApi.search_shows(@query, offset, SEARCH_PAGE_SIZE)
    @pagy = catalog_pagination([results.total, SEARCH_RESULT_LIMIT].min, SEARCH_PAGE_SIZE)
    @podcasts = results.items
  end

  private

  def catalog_pagination(count, items)
    link_params = ->(params) { { "page" => params["page"], "query" => @query }.compact }
    Pagy.new(count: count, items: items, page: @page, params: link_params)
  end

  def set_catalog_page
    page = params.fetch(:page, "1")
    @page = page.to_i if page.is_a?(String) && page.match?(/\A[0-9]+\z/)
    return if @page&.positive?

    render_catalog_error("Use a positive whole number for the page.", status: :bad_request,
                         back_path: catalog_first_page, back_label: "Back to page 1")
  end

  def catalog_page_not_found
    render_catalog_error("That page is outside the available results.", status: :not_found,
                         back_path: catalog_first_page, back_label: "Back to page 1")
  end

  def catalog_first_page
    if action_name == "search"
      podcasts_search_path(query: catalog_query)
    else
      podcasts_show_path(params[:id], query: catalog_query)
    end
  end
end
