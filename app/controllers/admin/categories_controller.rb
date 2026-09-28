module Admin
  # Forum categories under /admin (AJ2). An admin creates the top-level
  # groupings the forum threads hang under; a category is only a name. The
  # public side reads them via Forum::CategoriesController — this side just
  # manages the list. Destroying a category removes its threads and their posts
  # (the forum associations cascade), so the index shows how much a category
  # holds before the button is pressed.
  class CategoriesController < BaseController
    def index
      @categories = ForumCategory.order(:name)
    end

    def new
    end

    def create
      @category = ForumCategory.new(name: params.expect(forum_category: [ :name ]).fetch(:name).to_s.strip)

      if @category.save
        redirect_to admin_categories_path, notice: "Category created."
      else
        flash.now[:alert] = @category.errors.full_messages.to_sentence
        render :new, status: :unprocessable_content
      end
    end

    def destroy
      category = ForumCategory.find(params[:id])
      category.destroy
      redirect_to admin_categories_path, notice: "Category removed."
    end
  end
end
