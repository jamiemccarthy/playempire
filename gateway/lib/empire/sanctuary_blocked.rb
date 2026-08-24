module Empire
  # Raised by any view that gathers `xdump` data for a player: the session's
  # country has not yet run `break`. The server refuses every game-state
  # table to a sanctuary country (`PLAN.md` §2.5), so there is nothing for a
  # structured view to gather until it does.
  class SanctuaryBlocked < StandardError; end
end
