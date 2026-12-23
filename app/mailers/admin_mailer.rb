class AdminMailer < ApplicationMailer
  # The weekly summary to one admin (D-73). The summary is built here, when the
  # mail is sent, so it reads the dashboard's findings as they are then.
  def weekly_summary
    @admin = params[:admin]
    @summary = AdminWeeklySummary.new(to: params[:to] || Time.current)
    mail to: @admin.email_address,
         subject: "Play Empire: the week to #{@summary.to.utc.strftime("%Y-%m-%d")}"
  end
end
