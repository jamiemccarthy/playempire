# Deletes sign-ups that were never finished. A SignupSession holds its email
# address in plain text, so an abandoned one is kept only until its link has
# expired. Scheduled hourly; see config/recurring.yml.
class PurgeExpiredSignupSessionsJob < ApplicationJob
  queue_as :default

  def perform = SignupSession.expired.delete_all
end
