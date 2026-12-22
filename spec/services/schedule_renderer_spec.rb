require "rails_helper"

# R-20
RSpec.describe ScheduleRenderer, type: :service do
  describe "#render" do
    context "when no starts_at is set (blitz shape)" do
      it "produces just the repeating update line" do
        options = GameOptions.new(name: "alpha")

        expect(ScheduleRenderer.new(options).render).to eq("every 120 minutes")
      end

      it "uses the custom update_minutes" do
        options = GameOptions.new(name: "alpha", update_minutes: 15)

        expect(ScheduleRenderer.new(options).render).to eq("every 15 minutes")
      end

      it "puts the anchor's minute first, so Empire counts the repeats from it" do
        options = GameOptions.new(name: "alpha")
        anchor = Time.utc(2026, 10, 22, 9, 41, 37)

        expect(ScheduleRenderer.new(options, anchor: anchor).render).to eq("2026-10-22 09:41\nevery 120 minutes")
      end
    end

    context "when starts_at is set (daily shape)" do
      it "produces the start time followed by the repeating line" do
        starts_at = Time.utc(2030, 9, 12, 20, 0, 0)
        options = GameOptions.new(name: "alpha", starts_at: starts_at)

        expect(ScheduleRenderer.new(options).render)
          .to eq("2030-09-12 20:00\nevery 120 minutes")
      end

      it "renders the starts_at time in Empire's expected format" do
        starts_at = Time.utc(2030, 9, 12, 20, 0, 0)
        options = GameOptions.new(name: "alpha", starts_at: starts_at)

        rendered = ScheduleRenderer.new(options).render
        first_line = rendered.split("\n").first

        expect(first_line).to eq("2030-09-12 20:00")
      end
    end

    context "when ends_at is set (scheduled end shape)" do
      it "produces the repeating line with until on the same line" do
        ends_at = Time.utc(2030, 9, 19, 20, 0, 0)
        options = GameOptions.new(name: "alpha", ends_at: ends_at)

        expect(ScheduleRenderer.new(options).render)
          .to eq("every 120 minutes until 2030-09-19 20:00")
      end

      it "renders the ends_at time in Empire's expected format" do
        ends_at = Time.utc(2030, 9, 19, 20, 0, 0)
        options = GameOptions.new(name: "alpha", ends_at: ends_at)

        rendered = ScheduleRenderer.new(options).render
        last_line = rendered.split("\n").last

        expect(last_line).to eq("every 120 minutes until 2030-09-19 20:00")
      end
    end

    context "when both starts_at and ends_at are set" do
      it "produces the start time, then the repeating line with until" do
        starts_at = Time.utc(2030, 9, 12, 20, 0, 0)
        ends_at = Time.utc(2030, 9, 19, 20, 0, 0)
        options = GameOptions.new(name: "alpha", starts_at: starts_at, ends_at: ends_at)

        expect(ScheduleRenderer.new(options).render)
          .to eq("2030-09-12 20:00\nevery 120 minutes until 2030-09-19 20:00")
      end
    end
  end
end
