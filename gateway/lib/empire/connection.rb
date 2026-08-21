require "socket"

module Empire
  # One TCP connection to an Empire server, framed into protocol lines.
  #
  # This class knows nothing about login, commands or prompts — it turns bytes
  # into Protocol::Line objects and lines of text into bytes. Empire::Session
  # holds the state machine.
  class Connection
    READ_SIZE = 64 * 1024

    attr_reader :host, :port

    def initialize(host:, port:, connect_timeout: 10)
      @host = host
      @port = port
      @socket = Socket.tcp(host, port, connect_timeout: connect_timeout)
      @buffer = +"".b
      @eof = false
    end

    # The next line of output, or nil once the server has closed its end.
    #
    # The stream is UTF-8 once the session has negotiated it. Malformed
    # sequences should not occur and `doc/clients-howto` says clients may
    # ignore them, so scrub rather than raise.
    def read_line
      loop do
        newline = @buffer.index("\n")
        if newline
          line = @buffer.slice!(0, newline + 1).chomp("\n")
          return Protocol.parse_line(line.force_encoding(Encoding::UTF_8).scrub)
        end

        return nil if @eof

        begin
          @buffer << @socket.readpartial(READ_SIZE)
        rescue EOFError, Errno::ECONNRESET
          @eof = true
          # A trailing fragment with no line feed is not a line; drop it.
          @buffer.clear
          return nil
        end
      end
    end

    # Send one line of input. The caller is responsible for what goes in it —
    # see Session#send_line, which is where input is checked before it gets
    # here.
    def write_line(text)
      @socket.write("#{text}\n")
    end

    # `doc/clients-howto`: after the server sends C_EXIT it drains its output
    # and shuts down its own end, so the client closes only after it has read
    # to end of stream.
    def close
      @socket.close unless @socket.closed?
    end

    def closed? = @socket.closed?
  end
end
