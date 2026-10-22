# Forum posts are public and signed with the author's display name, so a
# player sets one before writing (D-65).
module DisplayNameRequired
  extend ActiveSupport::Concern

  private

  def require_display_name
    return if current_user&.display_name.present?

    redirect_to account_path, alert: "Set a display name before posting. It's how other players will see you."
  end
end
