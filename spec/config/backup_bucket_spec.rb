require "rails_helper"

# Everything in the bucket Active Storage uses is public, and backups hold every
# country's Empire password (D-38).
# R-179
RSpec.describe "The bucket for game backups" do
  it "is a different one from the public bucket, in production" do
    template = Rails.root.join("config/deploy.yml").read
    env = YAML.safe_load(ERB.new(template, trim_mode: "-").result).dig("env", "clear")

    expect(env["BACKUP_BUCKET"]).to be_present
    expect(env["BACKUP_BUCKET"]).not_to eq(env["AWS_BUCKET"])
  end

  it "is a different one from the public bucket, in the example for development" do
    env = Rails.root.join(".env.example").read.scan(/^(AWS_BUCKET|BACKUP_BUCKET)=(.*)$/).to_h

    expect(env["BACKUP_BUCKET"]).to be_present
    expect(env["BACKUP_BUCKET"]).not_to eq(env["AWS_BUCKET"])
  end
end
