class Reply < ApplicationRecord
  MAX_CONTENT_LENGTH = 5_000

  after_create_commit :append_new_reply
  belongs_to :user, optional: true
  belongs_to :comment

  validates :user, presence: true, on: :create
  validates :content, presence: true, length: { maximum: MAX_CONTENT_LENGTH }

  def append_new_reply
    reload
    count = comment.replies.count
    broadcast_action_to(
      comment.episode,
      action: :update_reply_count,
      target: "comment-#{comment_id}-link-to-replies",
      attributes: { "data-reply-count" => count },
      html: "#{count} Reply".pluralize(count)
    )
    author_id = user_id
    render_post = -> { ApplicationController.render(ReplyComponent.new(reply: self), layout: false) }
    html = render_post.call

    User.while_discussion_author_locked(author_id) do |author_exists|
      if author_id && !author_exists
        reload
        html = render_post.call
      end
      broadcast_append_to(comment.episode, target: "#{comment.replies_list_id}-list", html: html)
    end
  end
end
