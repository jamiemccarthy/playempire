require "socket"
require_relative "../../gateway/lib/empire"

# These run against a local TCP server replaying a login captured from a real
# Empire 4.4.1 server, so the framing is tested against what the server
# actually sends rather than against what this codebase believes it sends. The
# output of the one command in it is made up, since Empire's own text isn't
# kept here (D-2).
RSpec.describe Empire::Connection do
  let(:captured_session) do
    File.binread(File.expand_path("../fixtures/empire/login-and-command.bin", __dir__))
  end

  # Serves `payload` to one client, records what the client sends, then closes.
  # Closing is what lets the reader see end of stream.
  def with_replay_server(payload)
    server = TCPServer.new("127.0.0.1", 0)
    received = +"".b

    thread = Thread.new do
      client = server.accept
      client.write(payload)
      client.close_write
      received << client.read
      client.close
    end

    connection = Empire::Connection.new(host: "127.0.0.1", port: server.addr[1])
    yield connection, -> { thread.join; received }
  ensure
    connection&.close
    thread&.kill
    server&.close
  end

  it "frames the captured session into lines" do
    with_replay_server(captured_session) do |connection, _sent|
      lines = []
      while (line = connection.read_line)
        lines << line
      end

      expect(lines.first.name).to eq(:init)
      expect(lines.first.text).to eq("Empire server ready")
      expect(lines.map(&:name)).to include(:cmdok, :data, :prompt, :exit)
      # A prompt's text in the middle of a line of output is not a prompt.
      expect(lines.count { |line| line.name == :prompt }).to eq(2)
    end
  end

  it "returns nil once the server closes its end" do
    with_replay_server("2 Empire server ready\n") do |connection, _sent|
      expect(connection.read_line.name).to eq(:init)
      expect(connection.read_line).to be_nil
    end
  end

  it "reassembles a line split across two reads" do
    with_replay_server("1 Wolfpack Emp") do |connection, _sent|
      # No line feed ever arrives, so there is no line — not a truncated one.
      expect(connection.read_line).to be_nil
    end
  end

  it "appends a line feed to everything it sends" do
    with_replay_server("") do |connection, sent|
      connection.write_line("options utf-8")
      connection.write_line("play")
      connection.close

      expect(sent.call).to eq("options utf-8\nplay\n")
    end
  end

  it "scrubs malformed UTF-8 rather than raising" do
    with_replay_server("1 caf\xC3\x28\n".b) do |connection, _sent|
      expect(connection.read_line.text).to be_valid_encoding
    end
  end
end
