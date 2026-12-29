class CommentsController < ApplicationController
  before_action :authenticate_user!

  def index
  end

  def create
    @comment = current_user.comments.build(comment_params)
    saved = @comment.save

    respond_to do |format|
      format.html do
        if saved
          redirect_to episode_path(@comment.episode), status: :see_other
        else
          render :edit_draft, status: :unprocessable_content
        end
      end
      format.turbo_stream do
        form_comment = saved ? Comment.new(episode: @comment.episode, timestamp: 0) : @comment
        render turbo_stream: turbo_stream.replace("comment-form", partial: "comments/form",
                                                   locals: { comment: form_comment }),
               status: saved ? :ok : :unprocessable_content
      end
    end
  end

  private

  def comment_params
    params.permit(comment: [:episode, :timestamp, :content]).fetch(:comment, {})
  end
end
