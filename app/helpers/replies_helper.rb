module RepliesHelper
  def reply_form_dom_id(comment)
    dom_id(comment, :reply_form)
  end
end
