require "rails_helper"

# Rails ignores a db/schema_cache.yml whose version differs from the
# database's, printing "Ignoring db/schema_cache.yml because it has expired"
# on every boot and raising nothing. So a forgotten
# `bin/rails db:schema:cache:dump` after a migration goes unnoticed, and the
# cache stops saving production the table queries it exists to skip. This
# spec catches it instead.
RSpec.describe "db/schema_cache.yml" do
  it "has the same schema version as db/schema.rb" do
    cache = Rails.root.join("db/schema_cache.yml")
    skip("no db/schema_cache.yml yet; the first db:schema:cache:dump writes it") unless cache.exist?

    cache_version  = cache.read[/^version: (\d+)$/, 1]
    schema_version = Rails.root.join("db/schema.rb").read[/define\(version: ([\d_]+)\)/, 1]&.delete("_")

    expect(cache_version).to eq(schema_version),
      "db/schema_cache.yml is at #{cache_version.inspect} but db/schema.rb is at #{schema_version.inspect}; " \
      "run bin/rails db:schema:cache:dump"
  end
end
