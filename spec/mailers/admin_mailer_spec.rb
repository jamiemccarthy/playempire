require "rails_helper"

# R-125
RSpec.describe AdminMailer, type: :mailer do
  include ActiveSupport::Testing::TimeHelpers

  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:container_manager) { instance_double(ContainerManager, availability: :available, list: []) }
  let(:now) { Time.utc(2026, 11, 2, 13, 0, 0) }

  before do
    allow(ContainerManager).to receive(:new).and_return(container_manager)
    allow(EmpireGateway).to receive(:up?).and_return(true)
  end

  def text_of(mail) = mail.text_part.body.to_s

  it "lists the week's crashes per game, the games created, started and finished, and the dashboard's findings" do
    crashed = FactoryBot.create(:game, name: "crashy", container_name: "empire-game-1",
                                       created_at: now - 3.weeks, set_up_at: now - 3.weeks)
    travel_to(now - 2.days) { ContainerRestart.record([ { name: "empire-game-1", restart_count: 2 } ]) }
    travel_to(now - 10.days) { FactoryBot.create(:game, name: "older", status: "pending") }
    FactoryBot.create(:game, name: "fresh", status: "pending", created_at: now - 1.day)
    FactoryBot.create(:game, name: "begun", created_at: now - 3.days, set_up_at: now - 3.days, starts_at: now - 2.days)
    FactoryBot.create(:game, name: "done", status: "finished", created_at: now - 1.month, finished_at: now - 4.days)
    crashed.update!(deity_locked_until: now - 1.hour)

    mail = travel_to(now) { AdminMailer.with(admin: admin, to: now).weekly_summary }
    text = travel_to(now) { text_of(mail) }

    expect(mail.to).to eq([ admin.email_address ])
    expect(mail.subject).to include("2026-11-02")
    expect(text).to include("crashy: 2 times")
    expect(text).to match(/^Games created: begun, fresh$/).and match(/^Games started: begun$/).and match(/^Games finished: done$/)
    expect(text).to include("crashy: deity session lock was never released")
    expect(text).to include("/admin")
    expect(mail.html_part.body.to_s).to include("crashy: 2 times")
  end

  it "says when there was nothing to report" do
    text = travel_to(now) { text_of(AdminMailer.with(admin: admin, to: now).weekly_summary) }

    expect(text).to include("Docker:\n  (none)").and include("Games created: (none)").and include("flags now:\n  (nothing)")
  end
end
