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
    page.evaluate_script(<<~JS)
      (() => {
        const transcript = document.getElementById("empire-transcript")
        const controller = transcript && window.Stimulus.getControllerForElementAndIdentifier(transcript, "transcript")
        return Boolean(controller && controller.fetching)
      })()
    JS
  end
end

RSpec.configure do |config|
  config.include PlayPageHelpers, type: :system
end
