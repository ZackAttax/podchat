class Reply < ApplicationRecord
  MAX_CONTENT_LENGTH = 5_000

  after_create_commit :append_new_reply
  belongs_to :user
  belongs_to :comment

  validates :content, presence: true, length: { maximum: MAX_CONTENT_LENGTH }

  def append_new_reply
    count = comment.replies.count
    broadcast_action_to(
      comment.episode,
      action: :update_reply_count,
      target: "comment-#{comment_id}-link-to-replies",
      attributes: { "data-reply-count" => count },
      html: "#{count} Reply".pluralize(count)
    )
    broadcast_append_to(
      comment.episode,
      target: "#{comment.replies_list_id}-list",
      html: ApplicationController.render(
        ReplyComponent.new(reply: self),
        layout: false
      )
    )
  end
end
