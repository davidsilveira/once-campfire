require "application_system_test_case"

class DownloadingConversationsTest < ApplicationSystemTestCase
  setup do
    sign_in "jz@37signals.com"
    join_room rooms(:designers)
  end

  [ 1400, 390 ].each do |width|
    test "download keeps the conversation and composer usable at #{width}px" do
      page.current_window.resize_to(width, 1400)
      find("h1").click

      Dir.mktmpdir do |directory|
        page.driver.browser.execute_cdp "Browser.setDownloadBehavior", behavior: "allow", downloadPath: directory

        assert_link "Search"
        click_link "Download conversation as TXT"

        file = Pathname.new(directory).join("conversation-#{rooms(:designers).id}.txt")
        page.document.synchronize do
          raise Capybara::ExpectationNotMet, "Waiting for the transcript download" unless file.exist?
        end

        assert_includes file.read, messages(:first).plain_text_body
        assert_current_path room_path(rooms(:designers))

        send_message "Still in the conversation"
        find("h1").click
        click_link "Search"
        assert_current_path searches_path
      end
    ensure
      page.driver.browser.execute_cdp "Browser.setDownloadBehavior", behavior: "default"
      page.current_window.resize_to(1400, 1400)
    end
  end
end
