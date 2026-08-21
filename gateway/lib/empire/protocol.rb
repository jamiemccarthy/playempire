module Empire
  # Raised when the server sends something that is not a protocol line at all.
  class ProtocolError < StandardError; end

  # The Empire wire protocol: how the server frames a line of output, what the
  # number at the front of it means, and how to turn the text into something
  # renderable.
  #
  # The specification is `doc/clients-howto` in the empserver tree, and the
  # numbers come from `include/proto.h` there. Nothing in this module touches a
  # socket — see Empire::Connection for that.
  module Protocol
    # Output IDs. The server writes them as base-36 integers, so 10 arrives as
    # the character "a". The C header names each one C_CMDOK, C_DATA and so on;
    # those are the names to grep for in the empserver tree.
    IDS = {
      0  => :cmdok,    # C_CMDOK   login command succeeded
      1  => :data,     # C_DATA    ordinary output
      2  => :init,     # C_INIT    first: login prompt; second: protocol version
      3  => :exit,     # C_EXIT    session ending
      4  => :flush,    # C_FLUSH   argument prompt, mid-command
      5  => :noecho,   # C_NOECHO
      6  => :prompt,   # C_PROMPT  command prompt
      7  => :abort,    # C_ABORT
      8  => :redir,    # C_REDIR   write the command's output to a file
      9  => :pipe,     # C_PIPE    pipe the command's output to a shell command
      10 => :cmderr,   # C_CMDERR  login command failed
      11 => :badcmd,   # C_BADCMD  login command was malformed
      12 => :execute,  # C_EXECUTE send the contents of a file
      13 => :flash,    # C_FLASH   asynchronous message
      14 => :inform    # C_INFORM  unread telegram count changed
    }.freeze

    # The protocol version this client understands. The server sends it as the
    # text of the second C_INIT, and it has not changed in the game's history.
    VERSION = "2".freeze

    # Highlighting, once the session has negotiated UTF-8. In ASCII the high
    # bit of a text byte carries this instead, which is why Session sends
    # `options utf-8` before it sends `play`.
    SHIFT_OUT = "\x0e".freeze  # begin highlighting
    SHIFT_IN  = "\x0f".freeze  # end highlighting

    # Tabs in Empire output are real tab stops, not a fixed number of spaces.
    TAB_WIDTH = 8

    # One line of server output.
    Line = Struct.new(:id, :name, :text, keyword_init: true) do
      # `doc/clients-howto`: clients shall deal gracefully with IDs they don't
      # know, and the reference client treats them as ordinary output.
      def kind = name == :unknown ? :data : name
    end

    # What a C_PROMPT carries. Minutes is Empire's own count of connected time,
    # which means nothing once the gateway parks sessions open — the web client
    # shows its own figure instead.
    Prompt = Struct.new(:minutes, :btus, keyword_init: true)

    # Split one line of output into its ID and its text. The line arrives
    # without its terminating line feed.
    def self.parse_line(line)
      id_text, separator, text = line.partition(" ")
      raise ProtocolError, "output line has no ID separator" if separator.empty? && text.empty?

      id = Integer(id_text, 36)
      Line.new(id: id, name: IDS.fetch(id, :unknown), text: text)
    rescue ArgumentError
      raise ProtocolError, "output line does not start with a base-36 ID"
    end

    # The text of a C_PROMPT is minutes-used, a space, and BTUs-left, both in
    # decimal. `doc/clients-howto` tells clients to ignore anything after a
    # further space. Returns nil rather than raising if it will not parse: a
    # malformed prompt should not take the session down.
    def self.parse_prompt(text)
      minutes, btus = text.to_s.split(" ", 3)
      Prompt.new(minutes: Integer(minutes, 10), btus: Integer(btus, 10))
    rescue ArgumentError, TypeError
      nil
    end

    # Turn one line's text into runs of {text:, highlight:}, with tab stops
    # expanded and control characters dropped.
    #
    # Doing this here rather than in the browser means the web client never has
    # to know that highlighting arrives as shift-out and shift-in bytes, and
    # never has to reproduce Empire's tab stops in CSS.
    def self.decode_text(text)
      runs = []
      buffer = +""
      highlight = false
      column = 0

      finish_run = lambda do
        runs << { text: buffer.dup, highlight: highlight } unless buffer.empty?
        buffer.clear
      end

      text.to_s.each_char do |char|
        case char
        when SHIFT_OUT
          finish_run.call
          highlight = true
        when SHIFT_IN
          finish_run.call
          highlight = false
        when "\t"
          spaces = TAB_WIDTH - (column % TAB_WIDTH)
          buffer << " " * spaces
          column += spaces
        else
          # The bell, and anything else in the control range, carry no text.
          next if char.ord < 0x20 || char.ord == 0x7f

          buffer << char
          column += 1
        end
      end

      finish_run.call
      runs
    end

    # The decoded text with the highlighting thrown away. Useful for logging
    # and for anywhere a plain string is wanted.
    def self.plain_text(text)
      decode_text(text).map { |run| run[:text] }.join
    end
  end
end
