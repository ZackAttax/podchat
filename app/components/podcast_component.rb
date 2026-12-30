# frozen_string_literal: true

class PodcastComponent < ViewComponent::Base
  def initialize(podcast:, query: nil)
    @podcast = podcast
    @query = query
  end

end
