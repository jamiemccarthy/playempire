# The player who created a game ends it (D-85). Admins end games from the
# admin page (Admin::GamesController#finish).
class GameEndingsController < ApplicationController
  DEFAULT_REASON = "Ended by the player who created it.".freeze
  REASON_MAX_LENGTH = 200

  def create
    # Anyone but the creator, an admin included, gets a 404.
    game = Game.where(created_by: current_user).find_by!(name: params[:game_name])
    reason = params.expect(ending: [ :reason ]).fetch(:reason).to_s.strip.presence || DEFAULT_REASON
    reason = reason.truncate(REASON_MAX_LENGTH)
    # The reason is shown on the public game page and mailed to every player,
    # so it gets the same word check as a game's name. Checked after
    # truncating, so the check sees exactly what is stored.
    if Masking.mask(reason) != reason
      return redirect_to game_path(game), alert: "That reason isn't allowed. Choose different wording.",
                                          status: :see_other
    end

    GameEnder.new(game).declare(reason: reason, by: current_user)
    redirect_to game_path(game), notice: "#{game.name} is finished.", status: :see_other
  rescue ArgumentError => e
    redirect_to game_path(game), alert: e.message, status: :see_other
  end
end
