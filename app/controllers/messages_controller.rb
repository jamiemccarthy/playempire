# The messages between countries, stored in Rails because the free-form
# communication commands are intercepted in the gateway rather than sent to
# Empire (D-40). This is the inbox, the sent list and the composer: it reads the
# countries' messages, sends new ones through MessageDealer (which captures
# the exact recipient list), and hands each delivered message to
# MessageBroadcast so it lands on recipients' play pages without a refresh.
#
# Unlike the play screen, none of this needs a gateway session — a message is
# read and written purely in Postgres.
class MessagesController < ApplicationController
  before_action :set_game_and_country

  def index
    @messages = @country.received_deliveries
                        .includes(message: :sender)
                        .order(created_at: :desc)
    @sent_messages = @country.sent_messages.order(created_at: :desc)
  end

  def create
    attrs = params.expect(message: [ :kind, :body, :recipient_names ])
    kind = attrs[:kind]
    body = attrs[:body].to_s.strip

    raise ArgumentError, "Say something." if body.blank?

    to = kind == "direct" ? resolve_recipients(attrs[:recipient_names]) : nil

    message = MessageDealer.deliver(game: @game, sender: @country, kind: kind, body: body, to: to)
    raise ArgumentError, "That message has nobody waiting for it." if message.nil?

    MessageBroadcast.deliver(message)
    redirect_to game_messages_path(@game)
  rescue ArgumentError => e
    redirect_to game_messages_path(@game), alert: e.message
  end

  def mark_read
    @country.received_deliveries.unread.update_all(read_at: Time.current)
    redirect_to game_messages_path(@game), status: :see_other
  end

  # Pausing alerts is about the player, not the game: it silences a message's
  # live arrival on every open play page while the message still lands in the
  # inbox.
  def toggle_pause_alerts
    current_user.update!(pause_alerts: !current_user.pause_alerts)
    redirect_to game_messages_path(@game)
  end

  # The reader's personal word-list switch (D-41): whether the replaceable list
  # masks what their own inbox renders. The serious list masks regardless.
  def toggle_mask
    current_user.update!(mask_language: !current_user.mask_language)
    redirect_to game_messages_path(@game)
  end

  private

  # A telegram names its recipients, announced and allied messages do not.
  def resolve_recipients(names)
    names.to_s.split(",").map(&:strip).reject(&:empty?).map do |name|
      @game.countries.find_by(name: name) ||
        raise(ArgumentError, "No country named #{name.inspect}")
    end
  end

  def set_game_and_country
    @game = Game.find_by!(name: params[:game_name])
    @country = @game.country_for(current_user)

    redirect_without_country(@game) unless @country
  end
end
