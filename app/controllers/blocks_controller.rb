# Blocking a message's sender (D-41). Blocking is about two people, not a game,
# so these actions only need to know which player to block — they look it up
# from the message they are called about and store a global Block.
class BlocksController < ApplicationController
  before_action :set_game_and_country

  def create
    Block.place(current_user, target_user)
    redirect_to game_messages_path(@game)
  end

  def destroy
    Block.remove(current_user, target_user)
    redirect_to game_messages_path(@game), status: :see_other
  end

  private

  # The player behind the message being blocked, or nil when the message is
  # gone or was written by an unclaimed country. `Block.place`/`remove` treat
  # nil as "nothing to do" rather than erroring.
  def target_user
    @target_user ||= @game.messages.find_by(id: params[:id])&.sender&.user
  end

  def set_game_and_country
    @game = Game.find_by!(name: params[:game_name])
    @country = @game.country_for(current_user)

    redirect_to(game_claim_path(@game)) unless @country
  end
end
