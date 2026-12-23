class PlaysController < ApplicationController
  # Registers set_game_and_country and open_empire_session as before_actions,
  # in that order. This has to run before the rate limits below, which ask the
  # session what the server is waiting for. `rate_limit` registers its own
  # before_action at the point it is declared, so the order of these lines is
  # the order they run in. A spec pins it: "opens the session before the
  # limits run".
  include EmpireSessionScoped

  # Before the rate limits, so a line refused for the hour doesn't count.
  before_action :refuse_while_closed, only: :create

  # Everything the gateway can refuse arrives as one of these. None of them is
  # a bug in this app: the gateway restarts, Empire declines a command, the
  # private network hiccups. Say so and let the player try again.
  rescue_from EmpireGateway::Error, with: :report_gateway_trouble

  # Empire charges BTUs for nearly everything, which is the throttle for
  # ordinary play. These commands cost nothing there, so they are held to a
  # rate here instead (EmpireCommandLimit). Every limit is per country rather
  # than per address, so sending from somewhere else buys nothing. The strict
  # and relaxed tiers count each command on its own; the listing tier counts
  # all its commands together.
  rate_limit to: 3, within: 10.minutes, name: "empire-strict", only: :create,
             by: -> { empire_limit_key }, with: -> { refuse_too_fast },
             if: -> { empire_limit&.tier == EmpireCommandLimit::STRICT }

  rate_limit to: 20, within: 10.minutes, name: "empire-relaxed", only: :create,
             by: -> { empire_limit_key }, with: -> { refuse_too_fast },
             if: -> { empire_limit&.tier == EmpireCommandLimit::RELAXED }

  rate_limit to: 100, within: 10.minutes, name: "empire-listing", only: :create,
             by: -> { empire_limit_key }, with: -> { refuse_too_fast },
             if: -> { empire_limit&.tier == EmpireCommandLimit::LISTING }

  def show
    @stream = EmpireOutputBroadcast.stream_name(
      game: @game.name, country: @country.gateway_name
    )
    @scrollback = @country.scrollback
    @unread_messages = @country.received_deliveries.unread.count

    # Summarize what was missed from the stored visit, then record this one.
    @away = AwaySummary.for(country: @country, game: @game)
    @country.mark_seen!(turn: @game.turn)

    # Renewed on each visit. Safari drops a cookie set by JavaScript, as this
    # one is, after 7 days, but keeps one the server sets.
    cookies.permanent[:collapsed_panes] = cookies[:collapsed_panes] if cookies[:collapsed_panes].present?
  end

  def create
    # An empty line means something only as an answer — Empire reads it as no,
    # stop, or skip — so it goes through only while Empire is waiting for one.
    # At a command prompt it would do nothing. The page holds an empty answer
    # back until the question has been on screen a moment; this is the check
    # against what the gateway says right now.
    return head :no_content if command_line.empty? && !@session.awaiting_argument?

    # A ship name is stored in Empire and shown to every player, so a `name`
    # that would store a forbidden word is refused here rather than forwarded —
    # there is no render step to mask it on afterwards (D-41).
    if (refusal = NameModeration.refusal(command_line, session: @session))
      EmpireOutputBroadcast.deliver(
        game: @game.name, country: @country.gateway_name,
        payload: { kind: "refused", text: refusal }
      )
      return head :no_content
    end

    # Empire never sends a command back, so the transcript would show answers
    # with no questions. Echo it before sending, so the player sees it land
    # even if the command takes a moment. An answer to a question goes on the
    # question's own line, as a terminal shows it; an empty answer shows the
    # question with nothing after it.
    shown = sent_line
    if @session.awaiting_argument? && @session.question.present?
      EmpireOutputBroadcast.answer(
        game: @game.name, country: @country.gateway_name, question: @session.question, line: shown
      )
    else
      EmpireOutputBroadcast.echo(game: @game.name, country: @country.gateway_name, line: shown)
    end
    EmpireGateway.send_line(game: @game.name, session_id: @session.id, line: sent_line,
                            expect: checked_prompt)

    head :no_content
  end

  private

  # Outside its hours of play (D-91) a game takes nothing from a player: no
  # command, not even one that only reads, and no answer to a question. The
  # update at closing time ends any question still open (Empire aborts running
  # commands for it). The page's own reads go on, so the panes can still be
  # looked at.
  def refuse_while_closed
    return if @game.open_for_play?

    opening = @game.play_hours.next_opening(Time.current)
    EmpireOutputBroadcast.deliver(
      game: @game.name, country: @country.gateway_name,
      payload: { kind: "refused",
                 text: "The game is closed until #{opening.strftime("%H:%M")} UTC, so that wasn't sent." }
    )
    head :no_content
  end

  # Read here rather than in #create, because the rate limits consult it before
  # the action runs.
  def command_line
    @command_line ||= params.expect(command: [ :line ]).fetch(:line).to_s.strip
  end

  # The line as Empire gets it, and as the transcript shows it: a country name
  # typed in the wrong case respelled the way the game stores it, since Empire
  # matches country names case-sensitively (EmpireCommands::CountryNameCase).
  def sent_line
    @sent_line ||= EmpireCommands::CountryNameCase.correct(
      command_line,
      names: @game.countries.pluck(:name),
      question: (@session.question.to_s if @session.awaiting_argument?),
      broke_sanctuary: @country.broke_sanctuary?
    )
  end

  # The prompt the line was moderated and rate-limited against. A line typed
  # while a command runs with no question yet was checked as a command, so the
  # gateway refuses it if a question arrives before it is written.
  def checked_prompt
    if @session.awaiting_argument?
      { awaiting: "argument", question: @session.question.to_s }
    else
      { awaiting: "command" }
    end
  end

  # Which limit covers the line about to be sent, or nil.
  #
  # Nil unless the server is at a command prompt. A line sent while a command is
  # running is the answer to a question that command asked — the body of a
  # telegram, say — and its first word is prose, not a command to be counted.
  def empire_limit
    return @empire_limit if defined?(@empire_limit)

    @empire_limit = @session&.awaiting_command? ? EmpireCommandLimit.for(command_line) : nil
  end

  def empire_limit_key = "#{@country.id}:#{empire_limit.allowance}"

  def refuse_too_fast
    EmpireOutputBroadcast.deliver(
      game: @game.name,
      country: @country.gateway_name,
      payload: { kind: "refused",
                 text: "You are sending #{too_often_subject} too often. Try again in a few minutes." }
    )
    # 204, the same answer a command that was sent gets. The explanation is
    # already in the status line, and the page should stay where it is.
    head :no_content
  end

  def too_often_subject
    if empire_limit.tier == EmpireCommandLimit::LISTING
      "#{empire_limit.command} and the other map and listing commands"
    else
      empire_limit.command
    end
  end

  def report_gateway_trouble(error)
    Rails.logger.warn("[play] #{error.class}: #{error.message}")

    respond_to do |format|
      format.turbo_stream do
        EmpireOutputBroadcast.deliver(
          game: @game.name,
          country: @country.gateway_name,
          payload: { kind: "refused", text: error.message }
        )
        head :no_content
      end
      format.html { redirect_to root_path, alert: error.message }
    end
  end
end
