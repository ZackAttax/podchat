class EpisodesController < ApplicationController
  before_action :authenticate_user!
  before_action :add_search_to_breadcrumb

  def show
    @episode = SpotifyApi.find_episode(params[:id])
    if (show = @episode.show)
      add_breadcrumb show.name, podcasts_show_url(show.id, query: catalog_query)
    end
    add_breadcrumb @episode.name, episode_url(@episode.id, query: catalog_query)
    @comments = Comment.by_episode_in_order_by_timestamp(@episode.id).includes(:user, :replies)
    @comment = Comment.new(episode: @episode.id)
  end

  def index
  end

  def search
  end
end
