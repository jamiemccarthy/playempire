require "rails_helper"

# Guards config/initializers/semantic_logger.rb.
RSpec.describe "Logging of exceptions" do
  def raised
    yield
  rescue StandardError => e
    e
  end

  # The exception a log line carries once the subscribers have run. The
  # subscriber's own error would be swallowed by SemanticLogger, which logs it.
  def logged(exception)
    log = SemanticLogger::Log.new("Spec", :error)
    log.assign(message: "failed", exception: exception)
    allow(SemanticLogger::Logger.processor.logger).to receive(:error)
    SemanticLogger::Logger.call_subscribers(log)
    expect(SemanticLogger::Logger.processor.logger).not_to have_received(:error)
    log.exception
  end

  it "keeps the app's three lines nearest the error, and leaves the original alone" do
    original = raised { Integer("x") }
    original.set_backtrace([ "/bundle/gems/a.rb:1", "/ruby/lib/json.rb:2", "#{Rails.root}/app/b.rb:3", "/bundle/gems/c.rb:4",
                             "#{Rails.root}/lib/d.rb:5", "#{Rails.root}/app/e.rb:6", "#{Rails.root}/app/f.rb:7", "bin/rails:4" ])

    result = logged(original)

    expect(result).to be_an(ArgumentError)
    expect(result.message).to eq(original.message)
    expect(result.backtrace).to eq([ "app/b.rb:3", "lib/d.rb:5", "app/e.rb:6" ])
    expect(original.backtrace.size).to eq(8)
  end

  it "keeps the three lines nearest the error when none are the app's" do
    original = raised { Integer("x") }
    original.set_backtrace([ "/bundle/gems/a.rb:1", "/ruby/lib/json.rb:2", "/bundle/gems/c.rb:3", "bin/rails:4" ])

    expect(logged(original).backtrace).to eq([ "/bundle/gems/a.rb:1", "/ruby/lib/json.rb:2", "/bundle/gems/c.rb:3" ])
  end

  it "shortens an exception whose class takes no message, and the cause under it" do
    original = raised do
      raise ActiveRecord::RecordNotFound, "Couldn't find Game"
    rescue ActiveRecord::RecordNotFound
      raise ActiveJob::DeserializationError
    end

    result = logged(original)

    expect(result).to be_an(ActiveJob::DeserializationError)
    expect(result.message).to eq("Error while trying to deserialize arguments: Couldn't find Game")
    expect(result.backtrace.size).to be <= 3
    expect(result.cause).to be_an(ActiveRecord::RecordNotFound)
    expect(result.cause.message).to eq("Couldn't find Game")
    expect(result.cause.backtrace.size).to be <= 3
  end

  # ActionView::Template::Error reads its backtrace from the error it wraps.
  it "shortens an error raised in a page template, and leaves the original alone" do
    original = raised { ApplicationController.renderer.render(inline: "<%= Integer('x') %>") }
    lines = original.backtrace.size

    result = logged(original)

    expect(lines).to be > 3
    expect(result).to be_an(ActionView::Template::Error)
    expect(result.message).to eq(original.message)
    expect(result.backtrace.size).to be <= 3
    expect(result.cause.backtrace.size).to be <= 3
    expect(original.backtrace.size).to eq(lines)
  end

  it "leaves an exception that was never raised without a backtrace" do
    expect(logged(RuntimeError.new("boom")).backtrace).to be_nil
  end

  it "drops the backtrace of a page or record that wasn't found" do
    expect(logged(raised { raise ActionController::RoutingError, "No route matches" }).backtrace).to be_nil
    expect(logged(raised { raise ActiveRecord::RecordNotFound, "Couldn't find Game" }).backtrace).to be_nil
  end

  it "drops the cause of a record that wasn't found" do
    original = raised do
      Integer("x")
    rescue ArgumentError
      raise ActiveRecord::RecordNotFound, "Couldn't find Game"
    end

    expect(original.cause).to be_an(ArgumentError)
    expect(logged(original).cause).to be_nil
  end
end
