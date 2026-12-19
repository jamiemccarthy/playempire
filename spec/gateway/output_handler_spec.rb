require_relative "../../gateway/lib/empire"
require_relative "support/scripted_connection"

RSpec.describe Empire::OutputHandler do
  # Stands in for Empire::RailsClient and keeps what would have been posted.
  let(:client) do
    Class.new do
      def posts = @posts ||= Queue.new
      def post_output(**post) = posts << post
    end.new
  end

  def wait_until(seconds: 2)
    deadline = Time.now + seconds
    sleep 0.005 until yield || Time.now > deadline
    yield
  end

  # A session that logs in, is greeted, hears a flash and a telegram count,
  # reaches a command prompt, and is then closed with a notice.
  def play_through(country:, deity:)
    registry = Empire::Registry.new(
      connect: lambda { |_game|
        ScriptedConnection.new(
          [ ScriptedConnection::SUCCESSFUL_LOGIN, "1 Wolfpack Empire 4.4.1", "d Freedonia has declared WAR on you",
            "e You have a new telegram waiting ...", "6 0 640" ],
          block_at_end: true
        )
      },
      handler_for: ->(entry) { described_class.for(entry: entry, client: client) }
    )
    entry = registry.open(game: "alpha", country: country, password: "secret", deity: deity)
    expect(wait_until { entry.session.idle? }).to be_truthy
    registry.close(entry.id, notice: "closing")
  end

  def posted = Array.new(client.posts.size) { client.posts.pop }

  describe ".for" do
    it "posts a player's output to Rails, under their game and country" do
      play_through(country: "Freedonia", deity: false)

      posts = posted
      expect(posts.map { |post| post[:payload][:kind] }).to eq(%w[flash inform batch exit])
      expect(posts).to all(include(game: "alpha", country: "Freedonia"))
    end

    # R-136
    it "posts nothing for a deity session, from its greeting to its close" do
      play_through(country: "POGO", deity: true)

      expect(posted).to be_empty
    end
  end
end
