class ValidateCommentFields < ActiveRecord::Migration[8.1]
  NON_WHITESPACE = %q(U&'[^[:space:]\0085\00A0\1680\2000-\200A\2028\2029\202F\205F\3000]')
  CONTENT_PRESENT = "content ~ #{NON_WHITESPACE}"
  VALID_CONTENT = "content IS NOT NULL AND #{CONTENT_PRESENT} AND char_length(content) <= 5000"
  VALID_EPISODE = %q(episode IS NOT NULL AND episode COLLATE "C" ~ '^[0-9A-Za-z]{22}$')
  VALID_TIMESTAMP = '"timestamp" IS NOT NULL AND "timestamp" >= 0'

  def up
    add_column :comments, :legacy_values, :jsonb, default: {}, null: false

    execute <<~SQL
      UPDATE comments
      SET legacy_values =
            (CASE WHEN #{VALID_CONTENT} THEN '{}'::jsonb ELSE jsonb_build_object('content', content) END)
            || (CASE WHEN #{VALID_EPISODE} THEN '{}'::jsonb ELSE jsonb_build_object('episode', episode) END)
            || (CASE WHEN #{VALID_TIMESTAMP} THEN '{}'::jsonb ELSE jsonb_build_object('timestamp', "timestamp") END),
          content = CASE
            WHEN #{VALID_CONTENT} THEN content
            WHEN left(content, 5000) ~ #{NON_WHITESPACE} THEN left(content, 5000)
            ELSE '[Comment text unavailable]'
          END,
          episode = CASE WHEN #{VALID_EPISODE} THEN episode END,
          "timestamp" = CASE WHEN #{VALID_TIMESTAMP} THEN "timestamp" ELSE 0 END
      WHERE NOT (#{VALID_CONTENT}) OR NOT (#{VALID_EPISODE}) OR NOT (#{VALID_TIMESTAMP})
    SQL

    change_column_default :comments, :timestamp, from: 0, to: nil
    change_column_null :comments, :content, false
    change_column_null :comments, :timestamp, false
    add_check_constraint :comments, VALID_CONTENT, name: "comments_valid_content"
    add_check_constraint :comments, "(#{VALID_EPISODE}) OR (episode IS NULL AND legacy_values ? 'episode')",
                         name: "comments_valid_episode"
    add_check_constraint :comments, '"timestamp" >= 0', name: "comments_nonnegative_timestamp"
  end

  def down
    remove_check_constraint :comments, name: "comments_nonnegative_timestamp"
    remove_check_constraint :comments, name: "comments_valid_episode"
    remove_check_constraint :comments, name: "comments_valid_content"
    change_column_null :comments, :timestamp, true
    change_column_null :comments, :content, true
    change_column_default :comments, :timestamp, from: nil, to: 0

    execute <<~SQL
      UPDATE comments
      SET content = CASE WHEN legacy_values ? 'content' THEN legacy_values ->> 'content' ELSE content END,
          episode = CASE WHEN legacy_values ? 'episode' THEN legacy_values ->> 'episode' ELSE episode END,
          "timestamp" = CASE WHEN legacy_values ? 'timestamp' THEN (legacy_values ->> 'timestamp')::integer ELSE "timestamp" END
      WHERE legacy_values <> '{}'::jsonb
    SQL

    remove_column :comments, :legacy_values
  end
end
