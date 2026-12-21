# For system specs of the new-game form's start field
# (app/javascript/controllers/start_time_controller.js).
module StartTimeFieldHelpers
  # Sets the start field to a time (nil clears it) as typing would, so the
  # field's text and validity update.
  def set_start(time)
    value = time ? time.strftime("%Y-%m-%dT%H:%M") : ""
    page.execute_script(<<~JS, value)
      const field = document.getElementById("game_starts_at")
      field.value = arguments[0]
      field.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  def start_valid?
    page.evaluate_script("document.getElementById('game_starts_at').checkValidity()")
  end

  # A time whole minutes ahead of the start of the current minute, so the
  # field's text (rounded down to the minute) reads one less. Waits out the
  # last seconds of a minute, so the minute doesn't turn before the field reads it.
  def minutes_after_this_minute(zone, minutes)
    sleep(61 - Time.current.sec) if Time.current.sec > 55
    Time.find_zone(zone).now.beginning_of_minute + minutes.minutes
  end
end

RSpec.configure do |config|
  config.include StartTimeFieldHelpers, type: :system
end
