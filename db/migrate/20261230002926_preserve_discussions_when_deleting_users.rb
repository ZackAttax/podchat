class PreserveDiscussionsWhenDeletingUsers < ActiveRecord::Migration[8.1]
  DISCUSSION_TABLES = [:comments, :replies].freeze

  def up
    DISCUSSION_TABLES.each do |table|
      change_column_null table, :user_id, true
      remove_foreign_key table, :users
      add_foreign_key table, :users, on_delete: :nullify
    end
  end

  def down
    if DISCUSSION_TABLES.any? { |table| select_value("SELECT EXISTS (SELECT 1 FROM #{quote_table_name(table)} WHERE user_id IS NULL)") }
      raise ActiveRecord::IrreversibleMigration, "Deleted discussion authors cannot be restored"
    end

    DISCUSSION_TABLES.each do |table|
      remove_foreign_key table, :users
      add_foreign_key table, :users
      change_column_null table, :user_id, false
    end
  end
end
