require "rails_helper"

RSpec.describe EmpireSession, type: :service do
  def session_for(awaiting)
    EmpireSession.from_gateway(
      { "id" => "sess-1", "phase" => "playing", "awaiting" => awaiting }
    )
  end

  it "reads the session id the gateway assigned" do
    expect(session_for("command").id).to eq("sess-1")
  end

  it "knows the server is waiting for a command" do
    session = session_for("command")

    expect(session).to be_awaiting_command
    expect(session).not_to be_awaiting_argument
    expect(session).not_to be_busy
  end

  # A command that asks a question is still running while it is answered, so the
  # next line the player sends is the answer, not a command.
  it "knows the server is waiting for the answer to a question" do
    session = session_for("argument")

    expect(session).to be_awaiting_argument
    expect(session).not_to be_awaiting_command
  end

  it "knows a command is running and nothing is being waited for" do
    session = session_for(nil)

    expect(session).to be_busy
    expect(session).not_to be_awaiting_command
  end

  it "knows the session reached the playing phase" do
    expect(session_for("command")).to be_playing
  end

  it "tolerates a payload it was given nothing for" do
    session = EmpireSession.from_gateway(nil)

    expect(session.id).to be_nil
    expect(session).not_to be_awaiting_command
    expect(session).to be_busy
  end
end
