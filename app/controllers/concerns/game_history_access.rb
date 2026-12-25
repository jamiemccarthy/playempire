# Ownership rule for a game's history — the world snapshots, the command
# journal's timeline and the replay (D-36). Forum embeds show only finished games,
# to admins too (GameReferenceResolver).
#
# During a running game only admins may inspect a game's history: a player
# must not be able to read what their opponents are doing. After the game is
# finished it is public, so anyone can replay it. Non-admins get 404, not 403,
# matching the anti-enumeration principle used throughout the auth system: a
# signed-in non-admin cannot tell a history route exists for a running game.
module GameHistoryAccess
  extend ActiveSupport::Concern

  private

  # The caller is expected to have set `@game`. Returns silently when the
  # viewer is allowed, and raises 404 (acting as though the route does not
  # exist) otherwise.
  def require_history_access!
    return if @game.history_visible_to?(current_user)

    raise ActionController::RoutingError, "Not Found"
  end
end
