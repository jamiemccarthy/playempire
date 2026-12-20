# The uncompressed size of `archive`, so an append can say where in the whole
# text it landed without unzipping anything (Scrollback.append!).
class AddArchivedBytesToScrollbacks < ActiveRecord::Migration[8.1]
  def up
    add_column :scrollbacks, :archived_bytes, :bigint, default: 0, null: false

    # A gzip file's last four bytes are its uncompressed size, lowest byte
    # first. One short update: the table holds one row per country in a game.
    safety_assured do
      execute <<~SQL
        UPDATE scrollbacks
        SET archived_bytes = get_byte(archive, octet_length(archive) - 4)::bigint
                           + get_byte(archive, octet_length(archive) - 3)::bigint * 256
                           + get_byte(archive, octet_length(archive) - 2)::bigint * 65536
                           + get_byte(archive, octet_length(archive) - 1)::bigint * 16777216
        WHERE octet_length(archive) >= 4
      SQL
    end
  end

  def down
    remove_column :scrollbacks, :archived_bytes
  end
end
