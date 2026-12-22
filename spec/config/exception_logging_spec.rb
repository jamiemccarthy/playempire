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

  it "keeps at most three lines of backtrace, none from a gem" do
    original = raised { Integer("x") }
    original.set_backtrace([ "/bundle/gems/a.rb:1", "/rails/app/b.rb:2", "/rails/app/c.rb:3", "/bundle/gems/d.rb:4",
                             "/rails/app/e.rb:5", "/rails/app/f.rb:6" ])

    result = logged(original)

    expect(result).to be_an(ArgumentError)
    expect(result.message).to eq(original.message)
    expect(result.backtrace.size).to eq(3)
    expect(result.backtrace).to all(start_with("/rails/app/"))
    expect(original.backtrace.size).to eq(6)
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

  it "leaves an exception that was never raised without a backtrace" do
    expect(logged(RuntimeError.new("boom")).backtrace).to be_nil
  end

  it "drops the backtrace of a page or record that wasn't found" do
    expect(logged(raised { raise ActionController::RoutingError, "No route matches" }).backtrace).to be_nil
    expect(logged(raised { raise ActiveRecord::RecordNotFound, "Couldn't find Game" }).backtrace).to be_nil
  end
end
