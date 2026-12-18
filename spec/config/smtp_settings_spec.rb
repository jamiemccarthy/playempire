require "rails_helper"
require "socket"

# Guards config.action_mailer.smtp_settings in config/environments/production.rb,
# which no other spec loads.
RSpec.describe "Production SMTP settings" do
  # A mail server whose greeting doesn't offer STARTTLS. Records every line it
  # is sent.
  def with_server_lacking_tls
    server = TCPServer.new("127.0.0.1", 0)
    received = []
    thread = Thread.new do
      client = server.accept
      client.write("220 test ESMTP\r\n")
      while (line = client.gets)
        received << line.chomp
        case line
        when /\AEHLO/i then client.write("250-test\r\n250 AUTH LOGIN\r\n")
        when /\AAUTH/i then client.write("334 VXNlcm5hbWU6\r\n")
        when /\AQUIT/i then client.write("221 bye\r\n")
        else client.write("535 5.7.8 Authentication failed\r\n")
        end
      end
    end

    yield server.addr[1], received
  ensure
    server&.close
    thread&.kill
  end

  def production_smtp_settings
    source = Rails.root.join("config/environments/production.rb").read
    eval(source[/^  config\.action_mailer\.smtp_settings = (\{.*?^  \})/m, 1]) # rubocop:disable Security/Eval
  end

  it "does not log in to a server that offers no TLS, so the key is never sent in plain text" do
    with_server_lacking_tls do |port, received|
      mail = Mail.new(from: "a@example.com", to: "b@example.com", subject: "s", body: "b")
      mail.delivery_method(:smtp, production_smtp_settings.merge(
        address: "127.0.0.1", port: port, user_name: "login", password: "smtp-key"
      ))

      expect { mail.deliver }.to raise_error(Net::SMTPUnsupportedCommand, /STARTTLS/)
      expect(received).to include(a_string_starting_with("EHLO"))
      expect(received.grep(/\AAUTH/i)).to be_empty
    end
  end
end
