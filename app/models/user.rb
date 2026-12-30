# frozen_string_literal: true
require 'date'
class User < ApplicationRecord
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :confirmable, :omniauthable, omniauth_providers: %i[spotify]
  has_many :comments
  has_many :replies

  validates :username, format: { with: /\A[[:alnum:]_-]+\z/ }, allow_blank: true

  def public_username
    username.presence || "Listener #{id}"
  end

  def self.while_discussion_author_locked(author_id)
    return yield(false) unless author_id

    transaction do
      # Deletion takes the same row lock before removing authorship.
      yield lock.find_by(id: author_id).present?
    end
  end

  def delete_account!
    self.class.transaction(requires_new: true) do |transaction|
      lock!
      targets = discussion_author_targets
      destroy!

      transaction.after_commit do
        Rails.error.handle { ActionCable.server.remote_connections.where(current_user_id: id).disconnect(reconnect: false) }
        targets.each do |episode, authors|
          next if episode.blank?

          Rails.error.handle do
            label = I18n.t("discussion.deleted_listener")
            updates = authors.map do |_, target|
              ApplicationController.helpers.turbo_stream_action_tag(
                :update, target: target, template: ERB::Util.html_escape(label), data: { deleted_discussion_author: true }
              )
            end
            Turbo::StreamsChannel.broadcast_stream_to(episode, content: updates.join)
          end
        end
      end
    end
  end

  def self.from_omniauth(params)
    user = User.find_or_initialize_by(email: params[:info][:email]) do |user|
      user.spotify_uid = params[:uid]
      user.password = Devise.friendly_token[0, 20]
      user.skip_confirmation!
    end
    user.access_token = params[:credentials][:token]
    user.refresh_token = params[:credentials][:refresh_token]
    user.token_expires_at = Time.at(params[:credentials][:expires_at])
    user.save
    user
  end

  def get_currently_playing_episode_and_timestamp
    response = self.get_currently_playing
    id = response.dig('item', 'id')
    timestamp = response.dig('progress_ms')
    { id: id, timestamp: timestamp }
  end

  def get_currently_playing
    check_token
    response = SpotifyApi.get_currently_playing(self.access_token)
    if response[:code] == "401"
      refresh_response = SpotifyApi.get_refresh_token(self.refresh_token)
      update_tokens(refresh_response) if refresh_response[:code] == "200"
      SpotifyApi.get_currently_playing(self.access_token)
    else
      response
    end
  end

  def check_token
    if token_expired?
      refresh_response = SpotifyApi.get_refresh_token(self.refresh_token)
      update_tokens(refresh_response) if refresh_response[:code] == "200"
    end
  end

  def update_tokens(response)
    self.access_token = response[:access_token]
    self.refresh_token = response[:refresh_token] if response[:refresh_token].present?
    self.token_expires_at = Time.now + response[:expires_in]
    self.save
  end

  def token_expired?
    current_datetime = DateTime.now
    token_expires_at < current_datetime
  end

  private

  def discussion_author_targets
    comment_prefix = ActionView::RecordIdentifier.dom_class(Comment, :author)
    reply_prefix = ActionView::RecordIdentifier.dom_class(Reply, :author)
    comment_targets = comments.pluck(:episode, :id).map { |episode, id| [episode, "#{comment_prefix}_#{id}"] }
    reply_targets = replies.joins(:comment).pluck("comments.episode", "replies.id").map do |episode, id|
      [episode, "#{reply_prefix}_#{id}"]
    end

    (comment_targets + reply_targets).group_by(&:first)
  end
end
