# frozen_string_literal: true
class Comment < ApplicationRecord
  MAX_CONTENT_LENGTH = 5_000
  EPISODE_ID = /\A[0-9A-Za-z]{22}\z/
  TIMESTAMP_RANGE = 0..2_147_483_647

  before_create :check_currently_playing
  after_create_commit :append_new_comment
  scope :by_episode_in_order_by_timestamp, ->(episode) { where(episode: episode).order(:timestamp, :id) }
  belongs_to :user
  has_many :replies

  validates :content, presence: true, length: { maximum: MAX_CONTENT_LENGTH }
  validates :episode, format: { with: EPISODE_ID, message: "must be a 22-character Spotify episode ID" }
  validates :timestamp, numericality: {
    only_integer: true, in: TIMESTAMP_RANGE, message: "must be a whole number from 0 to #{TIMESTAMP_RANGE.end} milliseconds"
  }

  def human_readable_timestamp
    return unless TIMESTAMP_RANGE.cover?(timestamp) && !legacy_values&.key?("timestamp")

    seconds = timestamp / 1000
    hours = seconds / 3600
    minutes = (seconds % 3600) / 60
    remaining_seconds = seconds % 60

    sprintf('%02d:%02d:%02d', hours, minutes, remaining_seconds)
  end

  def replies_list_id
    "comment-#{id}-replies"
  end

  def list_id
    "#{episode}-comment-#{id}"
  end

  private

  def check_currently_playing
    return if user.access_token.blank?

    playback = user.get_currently_playing_episode_and_timestamp
    position = playback&.fetch(:timestamp, nil)
    if playback&.fetch(:id, nil) == episode && position.is_a?(Integer) && TIMESTAMP_RANGE.cover?(position)
      self.timestamp = position
    end
  end

  def find_closest_comment_dom_id
    Comment.by_episode_in_order_by_timestamp(episode)
      .where("(timestamp, id) < (?, ?)", timestamp, id)
      .reverse_order
      .first&.list_id
  end

  def append_new_comment
    predecessor_id = find_closest_comment_dom_id
    html = ApplicationController.render(CommentComponent.new(comment: self), layout: false)

    if predecessor_id
      broadcast_after_to(episode, target: predecessor_id, html: html)
    else
      broadcast_prepend_to(episode, target: "comment-list", html: html)
    end
  end
end
