# Says whether a new game could take a name, for the new-game form to show as
# the name is typed (game_name_controller.js). Answers with JSON:
# `{ "problem": "Name is reserved. Choose a different one." }`, or
# `{ "problem": null }` when the name is free to use. The rules are Game's own,
# checked again when the form is submitted.
class GameNameChecksController < ApplicationController
  rate_limit to: 60, within: 1.minute, name: "game-name-check",
             by: -> { current_user.id }, with: -> { head :too_many_requests }

  # GET /games/name_check?name=...
  def show
    render json: { problem: Game.name_problem(params[:name].to_s) }
  end
end
