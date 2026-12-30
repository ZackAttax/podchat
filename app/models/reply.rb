class Reply < ApplicationRecord
  after_create_commit :append_new_reply
  belongs_to :user, optional: true
  belongs_to :comment

  validates :user, presence: true, on: :create

  def append_new_reply
    reload
    broadcast_update_to(
      self.comment.episode,
      target:  "comment-#{self.comment_id}-link-to-replies",
      html: "#{ self.comment.replies.count } Reply".pluralize(self.comment.replies.count)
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
