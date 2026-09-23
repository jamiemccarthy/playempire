# A connection whose output is written in advance. The session reads exactly as
# far as it needs to, so a script in protocol order drives it faithfully
# without a socket.
#
# By default the script running out looks like the server hanging up, which is
# what most tests want. `block_at_end: true` instead makes it look like a live
# server with nothing to say, which is what a test needs when something else —
# a reading thread — has to still be running afterwards.
class ScriptedConnection
  # The login handshake as a real server sends it, up to the start of play.
  SUCCESSFUL_LOGIN = [
    "2 Empire server ready",
    "0 talking to empgw/0.1",
    "0 Accepted",
    "0 country name POGO",
    "0 password ok",
    "2 2"
  ].freeze

  def initialize(*raw_lines, block_at_end: false)
    @raw_lines = raw_lines.flatten
    @block_at_end = block_at_end
    @sent = []
    @closed = false
    @mutex = Mutex.new
  end

  def sent = @mutex.synchronize { @sent.dup }

  def read_line
    loop do
      raw = @mutex.synchronize { @raw_lines.shift }
      return Empire::Protocol.parse_line(raw) if raw
      return nil if !@block_at_end || @closed

      sleep 0.002
    end
  end

  def write_line(text) = @mutex.synchronize { @sent << text }
  def close = @closed = true
  def closed? = @closed
end

# Keeps everything a session hands to its handler, so a test can look at it.
class RecordingHandler < Empire::Session::Handler
  attr_reader :batches, :flashes, :informs, :closures, :refusals

  def initialize
    @batches = []
    @flashes = []
    @informs = []
    @closures = []
    @refusals = []
    @mutex = Mutex.new
  end

  # Keeps the journal record only when a batch carries one, so the equality a
  # test asserts on `{lines:, prompt:}` stays exact for the journal-less batches.
  def batch(lines:, prompt:, journal: nil) = record(@batches, { lines: lines, prompt: prompt }, journal)
  def flash(text:) = record(@flashes, text)
  def inform(text:) = record(@informs, text)
  def closed(text:) = record(@closures, text)
  def refused(reason:, detail:, text:) = record(@refusals, { reason: reason, detail: detail, text: text })

  private

  def record(collection, value, journal = nil)
    value = value.merge(journal: journal) if journal
    @mutex.synchronize { collection << value }
  end
end

# A connection that answers what it is told, rather than replaying a fixed
# script regardless. `replies` maps a written line to the raw protocol lines
# the server would send back; anything unmatched gets `default`.
#
# ScriptedConnection is enough when a test drives the session once. This one is
# for tests that run several commands in order, where a script would be drained
# by the reading thread before the second command was ever sent.
class ReactiveConnection
  def initialize(*login_lines, replies: {}, default: [])
    @pending = login_lines.flatten
    @replies = replies
    @default = default
    @sent = []
    @closed = false
    @mutex = Mutex.new
  end

  def sent = @mutex.synchronize { @sent.dup }

  def read_line
    loop do
      raw = @mutex.synchronize { @pending.shift }
      return Empire::Protocol.parse_line(raw) if raw
      return nil if @closed

      sleep 0.002
    end
  end

  def write_line(text)
    @mutex.synchronize do
      @sent << text
      @pending.concat(Array(@replies.fetch(text, @default)))
    end
  end

  def close = @closed = true
  def closed? = @closed
end
