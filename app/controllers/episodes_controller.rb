class EpisodesController < ApplicationController
  before_action :authenticate_user!
  before_action :add_search_to_breadcrumb

  def show
    @episode = SpotifyApi.find_episode(params[:id])
    if (show = @episode.show)
      add_breadcrumb show.name, podcasts_show_url(show.id, query: catalog_query)
    end
    add_breadcrumb @episode.name, episode_url(@episode.id, query: catalog_query)
    @comments = Comment.by_episode_in_order_by_timestamp(@episode.id).includes(:user)
    @reply_counts = Reply.where(comment_id: @comments.map(&:id)).group(:comment_id).count
    @comment = Comment.new(episode: @episode.id)
  end

  def discussion
    @episode_id = params[:id]
    return head :not_found unless Comment::EPISODE_ID.match?(@episode_id)

    @comments = Comment.by_episode_in_order_by_timestamp(@episode_id).includes(:user).load
    replies = Reply.where(comment_id: @comments.map(&:id))
    @reply_counts = replies.group(:comment_id).count
    expanded = params.permit(expanded: []).fetch(:expanded, [])
    @expanded_replies = replies.where(comment_id: expanded).includes(:user).order(:id).group_by(&:comment_id)

    no_store
    render layout: false
  end

  def index
  end

  def search
  end
end
