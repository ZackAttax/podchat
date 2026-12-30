# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_30_002926) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "comments", force: :cascade do |t|
    t.text "content", null: false
    t.bigint "user_id"
    t.string "episode"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "timestamp", null: false
    t.jsonb "legacy_values", default: {}, null: false
    t.index ["episode", "timestamp", "id"], name: "index_comments_on_episode_and_timestamp_and_id"
    t.index ["user_id"], name: "index_comments_on_user_id"
    t.check_constraint "\"timestamp\" >= 0", name: "comments_nonnegative_timestamp"
    t.check_constraint "content IS NOT NULL AND content ~ '[^[:space:]\u0085   - \u2028\u2029  　]'::text AND char_length(content) <= 5000", name: "comments_valid_content"
    t.check_constraint "episode IS NOT NULL AND (episode::text COLLATE \"C\") ~ '^[0-9A-Za-z]{22}$'::text OR episode IS NULL AND legacy_values ? 'episode'::text", name: "comments_valid_episode"
  end

  create_table "replies", force: :cascade do |t|
    t.text "content"
    t.bigint "user_id"
    t.bigint "comment_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["comment_id"], name: "index_replies_on_comment_id"
    t.index ["user_id"], name: "index_replies_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.string "confirmation_token"
    t.datetime "confirmed_at"
    t.datetime "confirmation_sent_at"
    t.string "unconfirmed_email"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "access_token"
    t.string "refresh_token"
    t.string "spotify_uid"
    t.datetime "token_expires_at"
    t.string "username"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "comments", "users", on_delete: :nullify
  add_foreign_key "replies", "comments"
  add_foreign_key "replies", "users", on_delete: :nullify
end
