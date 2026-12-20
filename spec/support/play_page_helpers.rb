module PlayPageHelpers
  # Waits until the play page can be sent output and will show it as sent.
  #
  # Turbo marks its stream source element `connected` once the WebSocket
  # subscription is live; a broadcast before that never arrives. The page then
  # fetches whatever was saved since it was rendered (transcript_controller.js).
  # Output delivered while that fetch is on its way can come back in its
  # answer, and the page shows the fetched copy, as a reload would, without
  # highlighting or alert marks, and drops the live one as a repeat. So this
  # also waits for the fetch to finish.
  def wait_for_subscription
    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all)
    Timeout.timeout(Capybara.default_max_wait_time) { sleep 0.05 while transcript_fetching? }
  end

  def transcript_fetching?
    stimulus_property("transcript", "fetching") == true
  end

  # Waits for the map controller's own lookup of the argument being typed,
  # which is a separate request from the command help's, to come back with
  # `type` ("SECT", "PATH" and so on).
  def wait_for_map_argument_type(type)
    wait_for_stimulus_property("map-interaction", "currentArgType", type)
  end

  # A property of the Stimulus controller `identifier`, read from the first
  # element that declares it. Nil when there is no such controller.
  def stimulus_property(identifier, property)
    page.evaluate_script(<<~JS, identifier, property)
      (() => {
        const [identifier, property] = arguments
        const element = document.querySelector(`[data-controller~="${identifier}"]`)
        const controller = element && window.Stimulus.getControllerForElementAndIdentifier(element, identifier)
        return controller ? controller[property] : null
      })()
    JS
  end

  # Polls until that property equals `expected`, and fails saying what it was
  # if it doesn't within Capybara's wait.
  def wait_for_stimulus_property(identifier, property, expected)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Capybara.default_max_wait_time
    value = stimulus_property(identifier, property)
    until value == expected || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.05
      value = stimulus_property(identifier, property)
    end
    expect(value).to eq(expected), "expected the #{identifier} controller's #{property} to become " \
      "#{expected.inspect} within #{Capybara.default_max_wait_time}s, but it was #{value.inspect}"
  end
end

RSpec.configure do |config|
  config.include PlayPageHelpers, type: :system
end
