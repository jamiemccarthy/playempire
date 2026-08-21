# Almost every feature spec needs to reach a real controller action, and
# ApplicationController#enforce_launch_gate 404s every non-root path until
# the launch flag is on (Rails.env.development? is the only other bypass, and
# specs run under RAILS_ENV=test). Default the flag on so specs read as
# ordinary request specs; specs that specifically cover pre-launch behavior
# (see spec/requests/homepage_spec.rb) disable it for their own examples.
RSpec.configure do |config|
  config.before do
    Flipper.enable(:f202608_launched)
  end
end
