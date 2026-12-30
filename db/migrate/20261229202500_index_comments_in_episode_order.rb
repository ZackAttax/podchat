class IndexCommentsInEpisodeOrder < ActiveRecord::Migration[8.1]
  def change
    add_index :comments, [:episode, :timestamp, :id]
  end
end
