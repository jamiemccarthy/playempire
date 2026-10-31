module Admin
  # Players under /admin, where an admin changes a display name after the
  # player has set it (D-65): to fix a mistake, or to clear one that shouldn't
  # stand, which sends the player back to choose again before their next post.
  # The name passes the same checks as on the account page (R-116).
  class UsersController < BaseController
    # Every player on one page; there are few enough that paging would only
    # get in the way of finding one with the browser's find.
    def index
      @users = User.order(Arel.sql("lower(display_name) NULLS LAST"), :id).preload(:email_address_record)
    end

    def edit
      @user = User.find(params[:id])
    end

    def update
      @user = User.find(params[:id])
      @user.display_name = params.expect(user: [ :display_name ]).fetch(:display_name)

      if @user.save
        notice = @user.display_name ? "Display name is now #{@user.display_name}." : "Display name cleared."
        redirect_to admin_users_path, notice: notice, status: :see_other
      else
        flash.now[:alert] = @user.errors.full_messages_for(:display_name).to_sentence
        render :edit, status: :unprocessable_content
      end
    end
  end
end
