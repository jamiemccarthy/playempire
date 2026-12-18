# The sign-up and password-reset mail jobs carry the raw token of the emailed
# link as an argument. Active Job logs a job's arguments when it is queued and
# when it runs, and config.filter_parameters doesn't apply to them, so mail
# jobs don't log theirs. spec/jobs/job_argument_logging_spec.rb checks it.
ActiveSupport.on_load(:action_mailer) { ActionMailer::MailDeliveryJob.log_arguments = false }
