# frozen_string_literal: true

class CommentComponent < ViewComponent::Base
  def initialize(comment:, reply_counts: nil)
    @comment = comment
    @reply_count = reply_counts ? reply_counts.fetch(comment.id, 0) : comment.replies.size
  end

  def reply_or_replies
    pluralize(@reply_count, "Reply")
  end
end
