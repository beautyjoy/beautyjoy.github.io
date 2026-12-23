# frozen_string_literal: true

require 'selenium-webdriver'
require 'capybara/selenium/driver'

# Capybara 3.40.0 (the latest release) ends every Chrome session reset with
#   Storage.clearDataForOrigin(origin: '*')
# Chrome 159+ rejects the wildcard with "invalid argument: * is not a valid URL",
# which fails every example in its after hook, whatever the page's a11y result.
#
# When Chrome refuses the wildcard, clear cookies with a command it still
# accepts. Local storage is left alone: no spec here depends on it.
# Remove this once Capybara ships a fix.
module CapybaraChromeResetFix
  private

  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    raise unless cmd == 'Storage.clearDataForOrigin' && params[:origin] == '*'

    super('Network.clearBrowserCookies')
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeResetFix)
