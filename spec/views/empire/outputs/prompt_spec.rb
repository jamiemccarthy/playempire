# frozen_string_literal: true

require "rails_helper"

RSpec.describe "empire/outputs/_prompt", type: :view do
  def render_prompt(text, command: "scrap")
    render partial: "empire/outputs/prompt",
           locals: { prompt: { type: "argument", text: text, command: command }, game: nil }
    Capybara.string(rendered)
  end

  # R-103
  it "shows one button per choice, each filling the answer field without sending" do
    page = render_prompt("Really scrap 2 ships [n]? ")

    buttons = page.all("button[data-action='command#prefill']")
    expect(buttons.map(&:text)).to eq(%w[Yes No])
    expect(buttons.map { |button| button["data-command-text-param"] }).to eq(%w[y n])
    expect(buttons).to all(satisfy { |button| button[:type] == "button" })
    expect(page).to have_no_css("button[type=submit]")
  end

  # R-103
  it "escapes a choice's label and text" do
    hostile = EmpireCommands::PromptTranslator::Choice.new(%(<b>"Yes"</b>), %("><script>alert(1)</script>))
    translation = EmpireCommands::PromptTranslator::Translation.new(meaning: "m", hint: "h", choices: [ hostile ])
    allow(EmpireCommands::PromptTranslator).to receive(:translate).and_return(translation)

    render_prompt("Really scrap 2 ships [n]? ")

    expect(rendered).not_to include("<script>alert(1)</script>")
    expect(rendered).not_to include("<b>")
    expect(rendered).to include("&lt;b&gt;")
  end

  # R-103
  it "shows no buttons for a free-form question, or one with no rule" do
    expect(render_prompt("Which lot to buy: ")).to have_no_css("button")
    expect(render_prompt("Country #: ")).to have_no_css("button")
  end
end
