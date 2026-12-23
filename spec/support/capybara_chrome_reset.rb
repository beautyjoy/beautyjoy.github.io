# frozen_string_literal: true

require 'capybara/selenium/driver'
require 'capybara/selenium/driver_specializations/chrome_driver'

# Chrome 158+ validates the origin passed to the `Storage.clearDataForOrigin`
# CDP command and rejects the '*' wildcard that Capybara 3.40.0 sends when it
# resets the session after every example:
#
#     Selenium::WebDriver::Error::InvalidArgumentError:
#       invalid argument: * is not a valid URL
#
# Because that happens in an `after` hook, every example failed, whatever the
# page looked like.
#
# This is fixed upstream (teamcapybara/capybara#2868) but not yet released, so
# this mirrors that fix: fall back to clearing all cookies, plus the storage of
# the origin that was just tested. It turns itself off once the installed
# Capybara has the fix -- at which point this file can be deleted.
module CapybaraChromeReset
  def reset!
    return unless @browser

    origin = origin_being_reset
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError => e
    raise unless e.message.include?('is not a valid URL')

    # `super` has already closed extra windows and navigated to about:blank;
    # only the final "clear the browser's data" step is left to do.
    execute_cdp('Network.clearBrowserCookies')
    execute_cdp('Storage.clearDataForOrigin', origin:, storageTypes: 'local_storage') if origin
  end

  private

  def origin_being_reset
    origin = Addressable::URI.parse(current_url)&.origin
    origin if origin&.start_with?('http')
  rescue StandardError
    nil
  end
end

chrome_driver = Capybara::Selenium::Driver::ChromeDriver
# `clear_browser_data` is the method the upstream fix introduces.
chrome_driver.prepend(CapybaraChromeReset) unless chrome_driver.private_method_defined?(:clear_browser_data)
