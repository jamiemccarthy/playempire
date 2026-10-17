require "rails_helper"

# R-35
RSpec.describe ScrollbackSweepJob, type: :job do
  let(:country) { FactoryBot.create(:country) }

  it "sweeps a row grown past the threshold into its gzipped archive" do
    row = Scrollback.create!(country: country, recent: "x" * (Scrollback::SWEEP_THRESHOLD + 1))

    ScrollbackSweepJob.perform_now

    row.reload
    expect(row.recent).to eq("")
    expect(Scrollback.gunzip(row.archive).bytesize).to eq(Scrollback::SWEEP_THRESHOLD + 1)
  end

  it "leaves a row under the threshold untouched" do
    Scrollback.create!(country: country, recent: "short")

    ScrollbackSweepJob.perform_now

    expect(Scrollback.find_by(country: country).recent).to eq("short")
  end

  it "appends onto an existing archive rather than replacing it" do
    row = Scrollback.create!(country: country, archive: Scrollback.gzip("old\n"),
                              recent: "x" * (Scrollback::SWEEP_THRESHOLD + 1))

    ScrollbackSweepJob.perform_now

    expect(Scrollback.gunzip(row.reload.archive)).to start_with("old\n")
  end
end
