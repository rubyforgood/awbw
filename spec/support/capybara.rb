# The default 2s wait is too tight for selenium + Turbo on loaded CI runners,
# causing intermittent failures where a Turbo redirect or debounced filter
# re-render lands just after the assertion times out. 5s removes that headroom
# without meaningfully slowing the suite (the wait only elapses on failure).
Capybara.default_max_wait_time = 5

# Chrome reports a node detached mid-query (e.g. by a Turbo/Stimulus re-render) as
# an "unknown error"; re-raise it as a stale element so Capybara's waiting retries it.
module DetachedNodeIsStaleElement
  DETACHED_NODE_MESSAGE = "does not belong to the document".freeze

  def error
    ex = super
    return ex unless ex.is_a?(Selenium::WebDriver::Error::UnknownError) && ex.message.include?(DETACHED_NODE_MESSAGE)
    Selenium::WebDriver::Error::StaleElementReferenceError.new(ex.message)
  end
end
Selenium::WebDriver::Remote::Response.prepend(DetachedNodeIsStaleElement)

# Capybara 3.40 resets Chrome between tests with Storage.clearDataForOrigin(origin: "*"),
# which Chrome 158+ rejects ("* is not a valid URL"), failing every system spec. Clear
# cookies browser-wide and the app server origin's storage instead.
module ChromeResetWithoutWildcardOrigin
  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    app_origin = Capybara.current_session.server&.base_url
    super(cmd, params.merge(origin: app_origin)) if app_origin
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeResetWithoutWildcardOrigin)

DEFAULT_SYSTEM_SPEC_SCREEN_SIZE = [ 1400, 1400 ].freeze

RSpec.configure do |config|
  config.before(:each, type: :system) do
    driven_by :selenium_chrome_headless
  end

  # Chrome stays open across examples, so a spec's resize_to would carry into the next one.
  config.after(:each, type: :system) do
    next unless page.driver.is_a?(Capybara::Selenium::Driver)

    page.current_window.resize_to(*DEFAULT_SYSTEM_SPEC_SCREEN_SIZE)
  end
end
