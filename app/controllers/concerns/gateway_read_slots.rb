# Caps how many pane reads (map, nation, news and relations, the away
# headlines, route previews) this web process runs at once. Each read holds a
# web thread while the gateway runs commands on the player's session, for up
# to EmpireGateway::VIEW_READ_TIMEOUT. The same threads carry the gateway's
# output posts, which the gateway drops when they wait too long, so a few
# threads are always left free of these reads. A read that finds no slot free
# fails at once, as EmpireGateway::Busy, and each controller answers it the
# way it answers any gateway refusal: the pane keeps what it shows, or says it
# couldn't be read, and is read again later.
#
# Include it after EmpireSessionScoped, so the slot is held around the reads
# and not while the country is looked up.
module GatewayReadSlots
  extend ActiveSupport::Concern

  # Web threads no pane read may take: the gateway's output posts, play input
  # and ordinary pages run on these.
  RESERVED_THREADS = 2
  # One process serves every game (Puma in single mode, config/puma.rb), so a
  # semaphore in memory is the whole count.
  SLOTS = [ Integer(ENV.fetch("RAILS_MAX_THREADS", 3)) - RESERVED_THREADS, 2 ].max
  SEMAPHORE = Concurrent::Semaphore.new(SLOTS)

  included do
    around_action :hold_gateway_read_slot
  end

  private

  def hold_gateway_read_slot
    raise EmpireGateway::Busy, "The server is busy. Try again in a moment." unless SEMAPHORE.try_acquire

    begin
      yield
    ensure
      SEMAPHORE.release
    end
  end
end
