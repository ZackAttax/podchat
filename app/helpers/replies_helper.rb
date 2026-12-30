module RepliesHelper
  def reply_form_dom_id(comment)
    dom_id(comment, :reply_form)
  end

  def reply_count_link(comment, count)
    link_to pluralize(count, "Reply"), comments_replies_index_path(comment),
            id: "comment-#{comment.id}-link-to-replies",
            data: { turbo_stream: comment.replies_list_id, reply_count: count },
            class: "text-xs text-indigo-600 hover:text-indigo-900"
  end
end
