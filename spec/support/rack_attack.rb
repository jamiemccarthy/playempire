# Off for every spec not tagged :rack_attack, so whether it is on never depends on
# which spec ran first.
Rack::Attack.enabled = false

RSpec.configure do |config|
  config.include ActiveSupport::Testing::TimeHelpers, :rack_attack

  config.before(:each, :rack_attack) do
    Rack::Attack.enabled = true
    # Rack::Attack.cache.store defaults to Rails.cache, which is
    # config.cache_store = :null_store in test — every read/write is a no-op,
    # so throttle counts never increment. Swap in a real in-memory store for
    # the duration of these specs; production/dev use Solid Cache, which
    # rack_attack.rb's own comments already document.
    @original_rack_attack_store = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    # Rack::Attack counts in fixed clock windows (a minute, an hour, a day). Start
    # every one together, frozen, so a spec's requests can't fall either side of a
    # boundary and be counted apart.
    travel_to Time.current.utc.beginning_of_day
  end

  config.after(:each, :rack_attack) do
    travel_back
    Rack::Attack.enabled = false
    Rack::Attack.cache.store = @original_rack_attack_store
  end
end
