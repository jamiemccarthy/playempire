require "rails_helper"
require "rake"

RSpec.describe "rake game:journal", type: :task do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.none? { |task| task.name == "game:journal" }
  end

  let(:game) { FactoryBot.create(:game, name: "vulcan", turn: 173) }
  let(:country) { FactoryBot.create(:country, game: game, name: "Freedonia", number: 1) }

  def record(sequence, turn)
    Command.create!(game: game, country: country, sequence: sequence, issued_at: Time.current,
                    command: "nation", turn: turn,
                    output: Command.gzip([ { "runs" => [ { "text" => "ok" } ] } ].to_json))
  end

  it "reports per-turn volume when some commands were stored with no turn" do
    record(1, nil)
    record(2, 173)
    record(3, 174)

    task = Rake::Task["game:journal"]
    task.reenable
    printed = nil
    with_env("GAME_NAME" => game.name) do
      printed = capture_stdout { task.invoke }
    end

    turns = printed.lines.grep(/\A(\d+|nil)\s+\d+\s/).map { |line| line.split.first }
    expect(turns).to eq(%w[173 174 nil])
  end

  def with_env(values)
    saved = values.keys.to_h { |key| [ key, ENV[key] ] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    saved.each { |key, value| ENV[key] = value }
  end

  def capture_stdout
    original = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = original
  end
end
