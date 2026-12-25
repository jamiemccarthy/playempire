module Forum
  # A thread is a titled conversation in a category. Building the first post
  # goes with it — a thread with a title and no opening post is an empty husk.
  # Reading a thread is open to signed-out visitors; starting one needs a
  # signed-in player. Words in a post run through the same moderation as an
  # in-game message (D-42), so a serious word records a hit and the render is
  # masked for a reader who has the mask on.
  class ThreadsController < ApplicationController
    include DisplayNameRequired

    allow_unauthenticated_access only: :show

    before_action :set_category
    before_action :require_display_name, only: %i[new create]

    # Forum pages are public, so spam there reaches signed-out readers too.
    # Per player; rack-attack adds a per-address limit across accounts (D-54).
    THREAD_LIMIT = 3
    rate_limit to: THREAD_LIMIT, within: 1.hour, name: "forum-thread", only: :create,
               by: -> { current_user.id },
               with: -> { redirect_to forum_category_path(@category), alert: "You're starting threads too fast. Try again later." }

    def new
      @thread = @category.threads.new
    end

    def create
      attrs = thread_params
      title = attrs[:title].to_s.strip
      body = attrs[:body].to_s.strip
      @thread = @category.threads.new(title: title, author: current_user)

      # The first post is created after the thread is saved: a post's
      # `belongs_to :thread` cannot pass against a not-yet-persisted thread, so
      # validating the two together would always fail.
      @post = ForumPost.new(body: body, author: current_user)
      @post.valid?
      problems = (@thread.valid? ? [] : @thread.errors.messages.values.flatten) + @post.errors.messages[:body]

      if problems.empty?
        ForumThread.transaction do
          @thread.save!
          @post.update!(thread: @thread)
        end
        redirect_to forum_category_thread_path(@category, @thread)
      else
        flash.now[:alert] = problems.join(" ")
        render :new, status: :unprocessable_content
      end
    end

    def show
      @thread = @category.threads.includes(posts: :author).find(params[:id])
      @posts = @thread.posts
      # Blocking is global and two-person (D-41): a reader who blocked the
      # author does not see their posts. The thread itself stays, with the
      # poster's words hidden from that reader only.
      @posts = @posts.reject { |post| current_user.blocked_with?(post.author) } if current_user
      @mask_words = current_user ? current_user.mask_language? : true
      # A separate object, not `@thread.posts.new`: that would add an unsaved
      # post to the same association @posts iterates.
      @post = ForumPost.new(thread: @thread)
    end

    private

    def set_category
      @category = ForumCategory.find(params[:category_id])
    end

    def thread_params
      params.expect(forum_thread: [ :title, :body ])
    end
  end
end
