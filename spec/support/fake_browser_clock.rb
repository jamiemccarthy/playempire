# Gives a system spec's browser a clock the spec controls, for testing code
# that acts as time passes (a countdown, text rewritten each minute).
#
#   install_fake_clock(at: Time.utc(2030, 6, 1, 12, 0, 30))   # before visit
#   visit some_path
#   advance_fake_clock(60)                                    # seconds
#
# In the page, Date and Date.now() read the chosen instant and stay there until
# the spec advances them. A setTimeout or setInterval of FAKE_FROM_MS or more
# waits for the fake clock, and advancing it runs each one that falls due, in
# order, with the clock set to its moment. Shorter timers run on the real
# clock, because Turbo and others wait on setTimeout(fn, 0) to let the page
# settle, and freezing those would stop the page working.
#
# Chrome runs the script in every document the tab loads until the spec ends,
# when it is removed so later specs get the real clock.
module FakeBrowserClock
  FAKE_FROM_MS = 1000

  SCRIPT = <<~JS.freeze
    (() => {
      const RealDate = Date
      const real = { setTimeout, setInterval, clearTimeout }
      const timers = new Map()
      let now = __START_MS__
      let nextId = 1e9

      window.Date = class extends RealDate {
        constructor(...args) { args.length ? super(...args) : super(now) }
        static now() { return now }
      }

      const schedule = (fn, delay, args, repeat) => {
        delay = Number(delay) || 0
        if (delay < #{FAKE_FROM_MS}) return (repeat ? real.setInterval : real.setTimeout).call(window, fn, delay, ...args)
        const id = nextId++
        timers.set(id, { fn, args, delay, due: now + delay, repeat })
        return id
      }
      window.setTimeout = (fn, delay, ...args) => schedule(fn, delay, args, false)
      window.setInterval = (fn, delay, ...args) => schedule(fn, delay, args, true)
      window.clearTimeout = window.clearInterval = (id) => {
        if (!timers.delete(id)) real.clearTimeout.call(window, id)
      }

      window.__fakeClock = {
        tick(ms) {
          const target = now + ms
          for (;;) {
            let id = null
            for (const [key, timer] of timers) {
              if (timer.due <= target && (id === null || timer.due < timers.get(id).due)) id = key
            }
            if (id === null) break
            const timer = timers.get(id)
            now = timer.due
            if (timer.repeat) { timer.due += timer.delay } else { timers.delete(id) }
            timer.fn(...timer.args)
          }
          now = target
        }
      }
    })()
  JS

  def install_fake_clock(at:)
    source = SCRIPT.sub("__START_MS__", (at.to_r * 1000).round.to_s)
    @fake_clock_script = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: source)
  end

  def advance_fake_clock(seconds)
    page.execute_script("window.__fakeClock.tick(arguments[0])", (seconds * 1000).round)
  end

  def remove_fake_clock
    return unless @fake_clock_script

    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument",
                                    identifier: @fake_clock_script["identifier"])
    @fake_clock_script = nil
  end
end

RSpec.configure do |config|
  config.include FakeBrowserClock, type: :system
  config.after(type: :system) { remove_fake_clock }
end
