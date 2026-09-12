require "rails_helper"

RSpec.describe ScheduleRenderer, type: :service do
  describe "#render" do
    context "when no starts_at is set (blitz shape)" do
      it "produces just the repeating update line" do
        options = GameOptions.new(name: "alpha")

        expect(ScheduleRenderer.new(options).render).to eq("every 10 minutes")
      end

      it "uses the custom update_minutes" do
        options = GameOptions.new(name: "alpha", update_minutes: 15)

        expect(ScheduleRenderer.new(options).render).to eq("every 15 minutes")
      end
    end

    context "when starts_at is set (daily shape)" do
      it "produces the start time followed by the repeating line" do
        starts_at = Time.utc(2026, 9, 12, 20, 0, 0)
        options = GameOptions.new(name: "alpha", starts_at: starts_at)

        expect(ScheduleRenderer.new(options).render)
          .to eq("2026-09-12T20:00:00Z\nevery 10 minutes")
      end

      it "renders the starts_at time in ISO 8601 format" do
        starts_at = Time.utc(2026, 9, 12, 20, 0, 0)
        options = GameOptions.new(name: "alpha", starts_at: starts_at)

        rendered = ScheduleRenderer.new(options).render
        first_line = rendered.split("\n").first

        expect(first_line).to eq(starts_at.iso8601)
      end
    end

    context "when ends_at is set (scheduled end shape)" do
      it "produces the repeating line followed by until" do
        ends_at = Time.utc(2026, 9, 19, 20, 0, 0)
        options = GameOptions.new(name: "alpha", ends_at: ends_at)

        expect(ScheduleRenderer.new(options).render)
          .to eq("every 10 minutes\nuntil 2026-09-19T20:00:00Z")
      end

      it "renders the ends_at time in ISO 8601 format" do
        ends_at = Time.utc(2026, 9, 19, 20, 0, 0)
        options = GameOptions.new(name: "alpha", ends_at: ends_at)

        rendered = ScheduleRenderer.new(options).render
        last_line = rendered.split("\n").last

        expect(last_line).to eq("until #{ends_at.iso8601}")
      end
    end

    context "when both starts_at and ends_at are set" do
      it "produces the start time, repeating line, and until" do
        starts_at = Time.utc(2026, 9, 12, 20, 0, 0)
        ends_at = Time.utc(2026, 9, 19, 20, 0, 0)
        options = GameOptions.new(name: "alpha", starts_at: starts_at, ends_at: ends_at)

        expect(ScheduleRenderer.new(options).render)
          .to eq("2026-09-12T20:00:00Z\nevery 10 minutes\nuntil 2026-09-19T20:00:00Z")
      end
    end
  end
end
