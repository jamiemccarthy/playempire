class ApplicationController < ActionController::Base
  include Pagy::Method

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  private

  # Adds fields the default process_action payload omits to the
  # "Completed #action" log entry.
  def append_info_to_payload(payload)
    super
    payload[:remote_addr]         = request.remote_ip
    payload[:resp_content_type]   = response.content_type
    payload[:resp_content_length] = response.content_length
  end
end
