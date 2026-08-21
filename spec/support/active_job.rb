# ActiveJob::Base.enqueue_after_transaction_commit = true (config/initializers/active_job.rb)
# defers every `deliver_later` / `perform_later` until the enclosing
# transaction commits. Request specs' implicit per-`create!`/`save!`
# transactions commit immediately (RSpec's own wrapping transaction is
# opened non-joinable, so it doesn't count as "open" for this purpose), so
# the job lands in the ActiveJob :test adapter's queue right away — no
# special handling needed to assert on `enqueued_jobs`. Actually running a
# job (so ActionMailer::Base.deliveries gets populated) still requires
# wrapping the call in `perform_enqueued_jobs { ... }`.
RSpec.configure do |config|
  config.include ActiveJob::TestHelper, type: :request
  config.include ActiveJob::TestHelper, type: :system
end
