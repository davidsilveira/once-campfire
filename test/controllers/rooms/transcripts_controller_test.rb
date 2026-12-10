require "test_helper"

class Rooms::TranscriptsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in :jz
  end

  test "ordinary members download the full history in creation and ID order" do
    room = rooms(:hq)
    users(:jz).update!(nickname: "Zé")
    base = Time.utc(2025, 1, 1)
    groups = 41.times.map do |index|
      3.times.map do |offset|
        room.messages.create!(creator: users(:jz), body: "Message #{index}-#{offset}", created_at: base - index.minutes)
      end
    end
    room.messages.create!(creator: users(:jz), body: "Deleted message").destroy!
    rooms(:designers).messages.create!(creator: users(:jz), body: "Other conversation")
    groups.first.first.boosts.create!(booster: users(:kevin), content: "Reaction")

    get room_transcript_url(room)

    assert_response :success
    assert_equal "text/plain; charset=utf-8", response.headers["Content-Type"]
    assert_match(/\Aattachment;.*filename="conversation-#{room.id}\.txt"/, response.headers["Content-Disposition"])
    assert_equal "no-store", response.headers["Cache-Control"]
    expected = groups.reverse.flatten.map do |message|
      "[#{message.created_at.utc.iso8601}] JZ (Zé)\n#{message.plain_text_body}\n\n"
    end.join
    assert_equal expected, response.body
  end

  test "transcript preserves Unicode and line breaks and names attached files" do
    room = rooms(:hq)
    room.messages.create!(creator: users(:jz), body: "<div>Olá 🌎<br>Second line</div>", created_at: Time.utc(2025, 1, 1))
    room.messages.create!(creator: users(:kevin), body: "File caption", created_at: Time.utc(2025, 1, 2),
      attachment: { io: StringIO.new("Binary content"), filename: "relatório.txt", content_type: "text/plain" })
    room.messages.create!(creator: users(:kevin), created_at: Time.utc(2025, 1, 3),
      attachment: { io: StringIO.new("More binary content"), filename: "notes.txt", content_type: "text/plain" })

    get room_transcript_url(room)

    assert_response :success
    assert_equal <<~TEXT, response.body
      [2025-01-01T00:00:00Z] JZ
      Olá 🌎
      Second line

      [2025-01-02T00:00:00Z] Kevin
      File caption
      relatório.txt

      [2025-01-03T00:00:00Z] Kevin
      notes.txt

    TEXT
  end

  test "an empty conversation downloads an empty text file" do
    get room_transcript_url(rooms(:hq))

    assert_response :success
    assert_equal "", response.body
    assert_equal "text/plain", response.media_type
    assert_match(/\Aattachment;/, response.headers["Content-Disposition"])
  end

  test "a member can download a closed room" do
    get room_transcript_url(rooms(:designers))

    assert_response :success
    assert_includes response.body, messages(:first).plain_text_body
  end

  test "a participant can download a direct conversation" do
    sign_in :kevin
    room = rooms(:david_and_kevin)
    room.messages.create!(creator: users(:david), body: "Private conversation")

    get room_transcript_url(room)

    assert_response :success
    assert_includes response.body, "Private conversation"
  end

  test "a guest is sent to sign in" do
    delete session_url

    get room_transcript_url(rooms(:hq))

    assert_redirected_to new_session_url
    assert_nil response.headers["Content-Disposition"]
  end

  test "nonmembers cannot download closed rooms or direct conversations" do
    [ rooms(:watercooler), rooms(:david_and_jason) ].each do |room|
      get room_transcript_url(room)

      assert_response :not_found
      assert_equal "", response.body
      assert_nil response.headers["Content-Disposition"]
    end
  end

  test "a member who left cannot download the conversation" do
    memberships(:jz_hq).destroy!

    get room_transcript_url(rooms(:hq))

    assert_response :not_found
    assert_equal "", response.body
  end
end
