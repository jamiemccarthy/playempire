module Forum
  # The board's divisions. Reading any of them is open to signed-out visitors;
  # posting happens through Threads.
  class CategoriesController < ApplicationController
    allow_unauthenticated_access only: %i[index show]

    def index
      @categories = ForumCategory.includes(:threads).order(:name)
    end

    def show
      @category = ForumCategory.find(params[:id])
      @threads = @category.threads.includes(:author).order(created_at: :desc)
    end
  end
end
