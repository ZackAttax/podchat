class RepliesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_current_comment

  def index
    @replies = @current_comment.replies.includes(:user).order(:id)
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to episode_url(@current_comment.episode) }
    end
  end

  def hide
    @count = @current_comment.replies.count
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to episode_url(@current_comment.episode) }
    end
  end

  def create
    @reply = @current_comment.replies.build(reply_params.merge(user: current_user))
    saved = @reply.save

    respond_to do |format|
      format.html do
        if saved
          redirect_to episode_path(@current_comment.episode), status: :see_other
        else
          render :edit_draft, status: :unprocessable_content
        end
      end
      format.turbo_stream do
        target = helpers.dom_id(@current_comment, :reply_form)
        render turbo_stream: turbo_stream.replace(target, partial: "replies/form",
                                                   locals: { reply: saved ? Reply.new : @reply, comment: @current_comment }),
               status: saved ? :ok : :unprocessable_content
      end
    end
  end

  private

  def set_current_comment
    comment_id = request.path_parameters[:comment_id].to_s
    @current_comment = Comment.find_by(id: comment_id) if comment_id.match?(/\A[0-9]+\z/)
    head :not_found unless @current_comment&.episode.present?
  end

  def reply_params
    params.permit(reply: [:content]).fetch(:reply, {})
  end
end
