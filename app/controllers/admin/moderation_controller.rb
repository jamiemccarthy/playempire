module Admin
  # The moderation queue: the reports players raised and the serious-word hits
  # that were recorded, one page an admin works through (AD10). Each shows its
  # context (the reported text, who wrote it, when) and a way to record that it
  # was dealt with. Resolving only stamps `resolved_at` — nothing is deleted,
  # so the record keeps showing what was reported and what was done.
  class ModerationController < BaseController
    def index
      @reports = Report.includes(:game).order(created_at: :desc).limit(200)
      @serious_matches = SeriousMatch.includes(:game, :recordable).order(created_at: :desc).limit(200)
    end

    # Mark one item resolved. `kind` says whether the id belongs to a report or
    # a serious match; an unknown kind is bad input.
    def resolve
      record = resolve_record
      record&.update!(resolved_at: Time.current)
      redirect_to admin_moderation_path
    end

    private

    def resolve_record
      case params[:kind]
      when "report" then Report.find_by(id: params[:id])
      when "serious_match" then SeriousMatch.find_by(id: params[:id])
      end
    end
  end
end
