module SystemClickHelpers
  # Bypasses Selenium's WebDriver coordinate-dispatch layer, which can
  # silently drop the resulting submit/click event in a long-lived headless
  # Chrome session. See the rails-turbo skill's references/system-specs.md
  # § Problem A.
  def js_click_button(text)
    el = find_button(text)
    page.execute_script("arguments[0].click()", el)
  end

  def js_click_link(text, **options)
    el = find_link(text, **options)
    page.execute_script("arguments[0].click()", el)
  end

  def click_button_accepting_confirm(text)
    el = find_button(text)
    page.execute_script(<<~JS, el)
      window.confirm = () => true;
      arguments[0].click();
    JS
  end

  # `fill_in` occasionally drops keystrokes in a long-lived Chrome session
  # (autofocus fields are the most common trigger). Verify the value stuck;
  # fall back to a direct JS set + input/change dispatch if not.
  def robust_fill_in(locator, with:, **options)
    fill_in(locator, with: with, **options)
    field = find_field(locator, **options)
    return if field.value == with

    page.execute_script(<<~JS, field, with)
      arguments[0].value = arguments[1];
      arguments[0].dispatchEvent(new Event('input', { bubbles: true }));
      arguments[0].dispatchEvent(new Event('change', { bubbles: true }));
    JS
  end
end

RSpec.configure do |config|
  config.include SystemClickHelpers, type: :system
end
