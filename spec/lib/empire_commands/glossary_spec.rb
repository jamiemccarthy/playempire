# frozen_string_literal: true

require "rails_helper"

require_relative "../../../lib/empire_commands/glossary"
require_relative "../../../lib/empire_commands/command_table"

RSpec.describe EmpireCommands::Glossary do
  describe ".all_placeholders" do
    it "returns a non-empty array" do
      expect(described_class.all_placeholders).not_to be_empty
    end

    it "returns sorted results" do
      placeholders = described_class.all_placeholders
      expect(placeholders).to eq(placeholders.sort)
    end

    it "includes SECT" do
      expect(described_class.all_placeholders).to include("SECT")
    end

    it "includes COMM" do
      expect(described_class.all_placeholders).to include("COMM")
    end
  end

  describe ".for" do
    it "returns a glossary entry with a description" do
      entry = described_class.for("SECT")
      expect(entry[:description]).to be_a(String)
      expect(entry[:description]).not_to be_empty
    end

    it "normalizes qualified names (ap-SECT → SECT)" do
      expect(described_class.for("ap-SECT")).to eq(described_class.for("SECT"))
    end

    it "normalizes yes/no flags (airburst? → airburst)" do
      expect(described_class.for("airburst?")).to eq(described_class.for("airburst"))
    end

    it "normalizes quoted alternatives" do
      expect(described_class.for('"build"')).to eq(described_class.for("build"))
    end

    it "raises KeyError for an unknown placeholder" do
      expect { described_class.for("NONEXISTENT_PLACEHOLDER") }.to raise_error(KeyError)
    end
  end

  describe ".has?" do
    it "returns true for known placeholders" do
      expect(described_class.has?("SECT")).to be(true)
    end

    it "returns false for unknown placeholders" do
      expect(described_class.has?("NONEXISTENT_PLACEHOLDER")).to be(false)
    end
  end

  # R-59
  describe "coverage: every placeholder in the command table has a glossary entry" do
    it "does not miss any extracted placeholder" do
      missing = described_class.all_placeholders.reject { |name| described_class.has?(name) }
      expect(missing).to be_empty,
                         "Missing glossary entries for: #{missing.inspect}"
    end
  end

  describe "manual page links" do
    let(:pages_dir) { Rails.root.join("app/views/manual/pages") }
    let(:existing_pages) do
      Dir.glob("#{pages_dir}/*.html.erb").map { |f| File.basename(f, ".html.erb") }.to_set
    end

    it "every referenced manual page exists" do
      referenced = described_class.referenced_manual_pages
      missing = referenced.reject { |page| existing_pages.include?(page) }
      expect(missing).to be_empty,
                         "Manual pages referenced but not found: #{missing.inspect}"
    end

    it "every entry has a description (manual_page may be nil)" do
      described_class::GLOSSES.each do |name, entry|
        expect(entry[:description]).to be_a(String),
                                       "#{name} has no description"
        expect(entry[:description]).not_to be_empty,
                                          "#{name} has an empty description"
      end
    end
  end

  describe "normalize" do
    it "strips quotes" do
      expect(described_class.normalize('"build"')).to eq("build")
    end

    it "takes the part after the last dash" do
      expect(described_class.normalize("ap-SECT")).to eq("SECT")
      expect(described_class.normalize("from-SHIP")).to eq("SHIP")
    end

    it "strips the ? suffix" do
      expect(described_class.normalize("airburst?")).to eq("airburst")
    end

    it "handles combined normalization" do
      expect(described_class.normalize("active-reserve?")).to eq("reserve")
    end

    it "returns the name unchanged when no normalization applies" do
      expect(described_class.normalize("SECT")).to eq("SECT")
    end
  end
end
