require "application_system_test_case"

class SendingMessagesTest < ApplicationSystemTestCase
  setup do
    sign_in "jz@37signals.com"
    join_room rooms(:designers)
  end

  test "existing message timestamps show seconds and keep date and tooltip formats" do
    message = messages(:third)
    message.update!(created_at: 1.day.ago.change(hour: 14, min: 5, sec: 9))
    join_room rooms(:designers)

    within_message message do
      timestamp = find('time[data-local-time-target="time"]', visible: :all)
      assert_equal message.created_at.iso8601, timestamp["datetime"]
      assert_message_timestamp

      date = find('time[data-local-time-target="date"]', visible: :all)
      expected_date = date.evaluate_script('new Intl.DateTimeFormat(undefined, { dateStyle: "long" }).format(new Date(this.dateTime))')
      expected_title = timestamp.evaluate_script('new Intl.DateTimeFormat(undefined, { dateStyle: "short", timeStyle: "short" }).format(new Date(this.dateTime))')

      assert_equal expected_date, date.text(:all)
      assert_equal expected_title, timestamp["title"]
      assert_equal expected_title, date["title"]
    end
  end

  [ 1400, 390 ].each do |width|
    test "sending messages between two users at #{width}px" do
      page.current_window.resize_to(width, 1400)
      within_message(messages(:third)) { assert_message_side :left }
      within_message(messages(:second)) { assert_message_side :right }

      using_session("Kevin") do
        sign_in "kevin@37signals.com"
        join_room rooms(:designers)
        page.current_window.resize_to(width, 1400)
      end

      join_room rooms(:designers)
      send_message "Is this thing on?"

      # The optimistic pending message is reconciled with the server broadcast even
      # though they no longer share a DOM id: exactly one element, no duplicate.
      assert_selector ".message__body", text: "Is this thing on?", count: 1
      assert_no_selector "[data-pending-message]"
      within(".message", text: "Is this thing on?") do
        assert_message_timestamp
        assert_message_side :left
      end

      using_session("Kevin") do
        assert_message_text "Is this thing on?"
        within(".message", text: "Is this thing on?") do
          assert_message_timestamp
          assert_message_side :right
        end

        send_message "Still here"
        within(".message", text: "Still here") { assert_message_side :left }

        send_message "👍👍"
        within(".message", text: "👍👍") do
          assert_no_selector ".message__avatar"
          assert_no_selector ".message__author"
          assert_message_side :left
        end
      end

      assert_message_text "👍👍"
      within(".message", text: "👍👍") do
        assert_message_timestamp
        assert_no_selector ".message__avatar"
        assert_message_side :right
      end

      [ nil, "Kevin" ].each do |session|
        using_session(session || Capybara.session_name) do
          page.refresh
          wait_for_cable_connection
          within(".message", text: "Is this thing on?") { assert_message_side(session ? :right : :left) }
          within(".message", text: "👍👍") { assert_message_side(session ? :left : :right) }
          assert_equal [ "Is this thing on?", "Still here", "👍👍" ], all(".message .lexxy-content").last(3).map(&:text)
        end
      end
    ensure
      page.current_window.resize_to(1400, 1400)
      using_session("Kevin") { page.current_window.resize_to(1400, 1400) }
    end

    test "a message on its way keeps its text and left alignment at #{width}px" do
      page.current_window.resize_to(width, 1400)
      text = %(sed 's/a/$&/' and echo $'b' and $$ and $` and $messageTimestamp$ end)
      # Author text can contain HTML characters, template placeholders, or an object's own method.
      name = "J$Z$ $constructor$"
      nickname = %(<b>Jay</b> & "Z" $body$ $messageTimestamp$ $&)
      author_label = "#{name} (#{nickname})"
      users(:jz).update!(name: name, nickname: nickname)
      join_room rooms(:designers)
      messages_before = all(".message", visible: :all).size

      # The server holds the message longer than the wait below, so the page shows it pending meanwhile.
      Message.define_singleton_method(:create_with_attachment!) { |attributes| sleep 3; super(attributes) }
      type_in_composer text
      click_on "send"

      assert_selector "[data-pending-message] .lexxy-content", exact_text: text
      assert_selector "[data-pending-message] .message__author", exact_text: author_label
      assert_no_selector "[data-pending-message] .message__author b"
      assert_equal messages_before + 1, all(".message", visible: :all).size
      within("[data-pending-message]") do
        assert_message_timestamp
        assert_message_side :left, actions: false
      end

      assert_selector ".message[data-message-id]:not([data-pending-message]) .lexxy-content", exact_text: text, wait: 10
      assert_no_selector "[data-pending-message]", visible: :all
      assert_selector ".message .lexxy-content", exact_text: text, count: 1
      within(".message", text: text) do
        assert_selector ".message__author", exact_text: author_label
        assert_no_selector ".message__author b"
        assert_message_side :left
      end
    ensure
      page.current_window.resize_to(1400, 1400)
      Message.singleton_class.remove_method(:create_with_attachment!)
    end
  end

  test "attachments follow their authors in direct conversations" do
    room = Rooms::Direct.create_for({ creator: users(:jz) }, users: [ users(:jz), users(:kevin) ])
    attachments = [ users(:jz), users(:kevin) ].map do |creator|
      room.messages.create_with_attachment! creator: creator, client_message_id: SecureRandom.uuid,
        attachment: { io: file_fixture("moon.jpg").open, filename: "moon.jpg", content_type: "image/jpeg" }
    end
    join_room room

    [ 1400, 390 ].each do |width|
      page.current_window.resize_to(width, 1400)
      attachments.zip([ :left, :right ]).each do |message, side|
        within_message message do
          assert_selector "img.message__attachment"
          assert_message_side side
        end
      end
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "search results follow ownership and keep room metadata readable" do
    own = rooms(:designers).messages.create! creator: users(:jz), body: "Alignment needle sent", client_message_id: "search-sent"
    received = rooms(:designers).messages.create! creator: users(:kevin), body: "Alignment needle received", client_message_id: "search-received"
    visit searches_url(q: "Alignment needle")

    [ 1400, 390 ].each do |width|
      page.current_window.resize_to(width, 1400)
      [ [ own, :left, "::before", '"→"' ], [ received, :right, "::after", '"←"' ] ].each do |message, side, pseudo, arrow|
        within_message message do
          assert_message_side side, actions: false
          assert_selector ".message__author", text: message.creator.name
          assert_selector ".message__room a", text: "Designers"
          assert_equal arrow, find(".message__room").evaluate_script("getComputedStyle(this, '#{pseudo}').content")
        end
      end
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "a message that can't be sent keeps the text as it was typed" do
    text = %(sed 's/a/$&/' and echo $'b' and $$ and $` and $messageTimestamp$ end)

    page.driver.browser.network_conditions = { offline: true, latency: 0, throughput: 0 }
    type_in_composer text
    click_on "send"

    assert_selector ".message--failed .lexxy-content", exact_text: text
  ensure
    page.driver.browser.delete_network_conditions
  end

  test "editing messages" do
    using_session("Kevin") do
      sign_in "kevin@37signals.com"
      join_room rooms(:designers)
    end

    within_message messages(:third) do
      reveal_message_actions
      find(".message__edit-btn").click
      fill_in_rich_text_area "message_body", with: "Redacted!"
      click_on "Save changes"
    end

    using_session("Kevin") do
      join_room rooms(:designers)

      assert_message_text "Redacted!"
    end
  end

  test "deleting messages" do
    using_session("Kevin") do
      sign_in "kevin@37signals.com"
      join_room rooms(:designers)

      assert_message_text "Third time's a charm."
    end

    within_message messages(:third) do
      reveal_message_actions
      find(".message__edit-btn").click

      accept_confirm do
        click_on "Delete message"
      end
    end

    using_session("Kevin") do
      assert_message_text "Third time's a charm.", count: 0
    end
  end

  test "a message isn't lost when the next one is sent before it left the browser" do
    holding_back_posts_of "Held one" do
      join_room rooms(:designers)

      send_message_without_waiting "Held one"
      send_message_without_waiting "Next one"

      assert_selector ".message[data-message-id]:not([data-pending-message]) .message__body", text: "Held one", wait: 5
      assert_selector ".message[data-message-id]:not([data-pending-message]) .message__body", text: "Next one"
    end

    assert_no_selector ".message--failed"
    assert_equal [ "Held one", "Next one" ], rooms(:designers).messages.ordered.last(2).map { it.plain_text_body.strip }
  end

  test "sending to a deleted room says so and marks the message failed" do
    rooms(:designers).destroy!

    send_message_without_waiting "Anyone here?"

    within ".composer" do
      assert_text "This room was deleted."
      assert_no_selector "form"
    end
    assert_selector ".message--failed .message__body", text: "Anyone here?"
  end

  test "sending a message after the session ended leads to signing in" do
    users(:jz).sessions.destroy_all

    send_message_without_waiting "Still there?"

    assert_current_path new_session_path
  end

  test "sending a message stops showing its author as typing" do
    using_session("Kevin") do
      sign_in "kevin@37signals.com"
      join_room rooms(:designers)
      type_in_composer "On my way"
    end

    assert_selector ".typing-indicator--active", text: "Kevin"

    using_session("Kevin") do
      press_in_composer :enter
    end

    assert_no_selector ".typing-indicator--active", wait: 3
  end

  private
    def assert_message_side(side, actions: true)
      bubble = find(".message__body-content")
      layout = bubble.evaluate_script <<~JS
        (() => {
          const rect = element => {
            const { left, right, width } = element.getBoundingClientRect()
            return { left, right, width }
          }
          const message = this.closest(".message")
          const avatar = message.querySelector(".message__avatar")
          return {
            bubble: rect(this), body: rect(this.closest(".message__body")), message: rect(message),
            meta: rect(this.querySelector(".message__meta")),
            avatar: avatar?.getClientRects().length ? rect(avatar) : null,
            direction: getComputedStyle(this).direction,
            overflow: document.documentElement.scrollWidth > window.innerWidth
          }
        })()
      JS
      bubble_rect, message_rect = layout.values_at("bubble", "message")
      left_gap = bubble_rect["left"] - message_rect["left"]
      right_gap = message_rect["right"] - bubble_rect["right"]
      if bubble_rect["width"] < message_rect["width"] / 2
        assert_operator left_gap, side == :left ? :< : :>, right_gap
      end
      edge = side == :left ? "left" : "right"
      assert_in_delta layout["body"][edge], bubble_rect[edge], 1
      assert_equal "ltr", layout["direction"]
      assert_not layout["overflow"], "Messages must not cause horizontal page overflow"
      assert_operator layout["meta"]["width"], :>, 0
      assert_operator layout["meta"]["left"], :>=, bubble_rect["left"] - 1
      assert_operator layout["meta"]["right"], :<=, bubble_rect["right"] + 1

      if avatar = layout["avatar"]
        if side == :left
          assert_operator avatar["left"], :<, bubble_rect["left"]
        else
          assert_operator avatar["right"], :>, bubble_rect["right"]
        end
      end

      if actions
        reveal_message_actions
        button = find(".message__options-btn").evaluate_script("({ left: this.getBoundingClientRect().left, right: this.getBoundingClientRect().right })")
        assert_operator button["left"], :>=, message_rect["left"]
        assert_operator button["right"], :<=, message_rect["right"]
        menu = find(".message__actions-menu").evaluate_script("({ left: this.getBoundingClientRect().left, right: this.getBoundingClientRect().right })")
        assert_operator menu["left"], :>=, 0
        assert_operator menu["right"], :<=, page.evaluate_script("window.innerWidth")
        assert_selector ".message__edit-btn", visible: side == :left ? :visible : :hidden
        find(".message__options-btn").click
      end
    end

    def assert_message_timestamp
      timestamp = find('time[data-local-time-target="time"]', visible: :all)
      expected, seconds = timestamp.evaluate_script <<~JS
        (() => {
          const formatter = new Intl.DateTimeFormat(undefined, { timeStyle: "medium" })
          const datetime = new Date(this.dateTime)
          return [formatter.format(datetime), formatter.formatToParts(datetime).find(part => part.type === "second")?.value]
        })()
      JS

      assert_not_nil seconds
      assert_selector 'time[data-local-time-target="time"]', exact_text: expected, visible: :all
      assert_includes timestamp.text(:all), seconds
    end

    def send_message_without_waiting(text)
      type_in_composer text
      press_in_composer :enter
      assert_no_selector "#composer lexxy-editor", text: text
    end

    def holding_back_posts_of(text, seconds: 1.5)
      script = page.driver.browser.execute_cdp "Page.addScriptToEvaluateOnNewDocument", source: <<~JS
        {
          const fetch = window.fetch
          window.fetch = (resource, options = {}) => {
            if (!String(options.body?.get?.("message[body]")).includes(#{text.to_json})) return fetch(resource, options)

            return new Promise((resolve, reject) => {
              const timer = setTimeout(() => fetch(resource, options).then(resolve, reject), #{(seconds * 1000).round})
              options.signal?.addEventListener("abort", () => {
                clearTimeout(timer)
                reject(new DOMException("The request was cancelled.", "AbortError"))
              })
            })
          }
        }
      JS

      yield
    ensure
      page.driver.browser.execute_cdp "Page.removeScriptToEvaluateOnNewDocument", identifier: script["identifier"] if script
    end
end
