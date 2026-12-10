class Rooms::TranscriptsController < ApplicationController
  include RoomScoped, ActionController::Live

  def show
    response.headers["Cache-Control"] = "no-store"

    send_stream(filename: "conversation-#{@room.id}.txt", type: "text/plain; charset=utf-8") do |stream|
      @room.messages.uncached do
        @room.messages.preload(:creator).with_rich_text_body_and_embeds.with_attached_attachment
          .find_each(cursor: [ :created_at, :id ], batch_size: 100) do |message|
            stream.write "[#{message.created_at.utc.iso8601}] #{helpers.message_author_label(message.creator)}\n"
            text = message.plain_text_body
            stream.write text
            if message.attachment? && text != message.attachment.filename.to_s
              stream.write "\n#{message.attachment.filename}"
            end
            stream.write "\n\n"
          end
      end
    end
  end

  private
    def set_room
      super
    rescue ActiveRecord::RecordNotFound
      head :not_found
    end
end
