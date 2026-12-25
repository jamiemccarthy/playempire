module Forum
  # A post is one answer in a thread. Posting needs a signed-in player; the
  # body runs through the same word lists and reporting as an in-game message
  # (D-42).
  class PostsController < ApplicationController
    include DisplayNameRequired

    before_action :set_category
    before_action :set_thread
    before_action :require_display_name

    # Per player; rack-attack adds a per-address limit across accounts (D-54).
    POST_LIMIT = 10
    rate_limit to: POST_LIMIT, within: 10.minutes, name: "forum-post", only: :create,
               by: -> { current_user.id },
               with: -> { redirect_to forum_category_thread_path(@category, @thread), alert: "You're posting too fast. Try again in a few minutes." }

    def create
      body = params.expect(forum_post: [ :body ])[:body].to_s.strip
      @post = @thread.posts.new(body: body, author: current_user)

      if @post.save
        redirect_to forum_category_thread_path(@category, @thread)
      else
        redirect_to forum_category_thread_path(@category, @thread), alert: @post.errors.messages[:body].first
      end
    end

    private

    def set_category
      @category = ForumCategory.find(params[:category_id])
    end

    def set_thread
      @thread = @category.threads.find(params[:thread_id])
    end
  end
end
