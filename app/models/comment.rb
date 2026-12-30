# frozen_string_literal: true
class Comment < ApplicationRecord
  MAX_CONTENT_LENGTH = 5_000
  EPISODE_ID = /\A[0-9A-Za-z]{22}\z/
  TIMESTAMP_RANGE = 0..2_147_483_647

  before_create :check_currently_playing
  after_create_commit :append_new_comment
  scope :by_episode_in_order_by_timestamp, ->(episode) { where(episode: episode).order(timestamp: :asc) }
  belongs_to :user, optional: true
  has_many :replies

  validates :user, presence: true, on: :create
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
    return if user&.access_token.blank?

    playback = user.get_currently_playing_episode_and_timestamp
    position = playback&.fetch(:timestamp, nil)
    if playback&.fetch(:id, nil) == episode && position.is_a?(Integer) && TIMESTAMP_RANGE.cover?(position)
      self.timestamp = position
    end
  end

  def find_closest_comment_dom_id
    Comment
      .where.not(id: id)
      .where("timestamp <= ? AND episode = ?", timestamp, episode)
      .order(timestamp: :desc, created_at: :desc)
      .first&.list_id
  end

  def append_new_comment
    reload
    author_id = user_id
    render_post = -> { ApplicationController.render(CommentComponent.new(comment: self), layout: false) }
    html = render_post.call

    User.while_discussion_author_locked(author_id) do |author_exists|
      if author_id && !author_exists
        reload
        html = render_post.call
      end
      broadcast_append_to(episode, target: determine_target_value, html: html)
    end
  end

  def determine_target_value
    # if there is no closest comment the target value is the comment list
    find_closest_comment_dom_id || "comment-list"
  end
end
