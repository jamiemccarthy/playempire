# Action Cable's test adapter records broadcasts so a request spec can assert
# on them, but it never delivers anything to a subscriber. A system spec drives
# a real browser that subscribes over a WebSocket, so it needs the in-process
# `async` adapter instead — the Capybara server runs in this process, so a
# broadcast made here reaches that browser.
RSpec.configure do |config|
  config.around(:each, type: :system) do |example|
    original = ActionCable.server.config.cable
    ActionCable.server.config.cable = { "adapter" => "async" }
    ActionCable.server.restart

    example.run

    ActionCable.server.restart
    ActionCable.server.config.cable = original
  end
end
