# The signed-in player's own account: their public display name and how many
# games they have played. A player sets their display name once; after that
# only an admin can change it (D-65).
class AccountsController < ApplicationController
  def show
    @user = current_user
  end

  def update
    @user = current_user
    if @user.display_name.present?
      redirect_to account_path, alert: "Your display name is set. Ask an admin if it needs to change."
      return
    end

    @user.display_name = params.expect(user: [ :display_name ]).fetch(:display_name)
    if @user.display_name.present? && @user.save
      redirect_to account_path, notice: "Your display name is #{@user.display_name}."
    else
      @user.errors.add(:display_name, "can't be blank") if @user.display_name.blank?
      flash.now[:alert] = @user.errors.full_messages_for(:display_name).to_sentence
      render :show, status: :unprocessable_content
    end
  end
end
