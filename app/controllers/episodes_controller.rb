class EpisodesController < ApplicationController
  before_action :authenticate_user!
  before_action :add_search_to_breadcrumb

  def show
    @episode = SpotifyApi.find_episode(params[:id])
    add_breadcrumb @episode.show.name, podcasts_show_url(@episode.show.id)
    add_breadcrumb @episode.name, episode_url(@episode.id)
    @comments = Comment.by_episode_in_order_by_timestamp(@episode.id).includes(:user)
    @reply_counts = Reply.where(comment_id: @comments.map(&:id)).group(:comment_id).count
    @comment = Comment.new(episode: @episode.id, timestamp: 0)
  end

  def index
  end

  def search
  end
end
