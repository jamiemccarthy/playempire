# Turns the world's news items (EmpireGateway.news) into the headlines that
# name one country, newest last. An item names a country when it is the actor
# or the victim. `story` carries two alternative wordings of the action with
# `%s` standing for the victim; the first is used, so the same item always
# reads the same.
class NewsHeadlines
  # `first_at` is when the item first happened; `last_at` when it last did,
  # the same time unless it happened more than once.
  Headline = Data.define(:text, :first_at, :last_at)

  # N_NAME_CHNG (include/news.h). This app claims and renames countries
  # through the deity's `edit` (EmpireCountryRename), and Empire credits the
  # news to the deity rather than the country, so the item can't say who.
  NAME_CHANGE = 33
  NAME_CHANGE_WORDING = "A country is claimed or renamed".freeze

  def self.naming(country:, items:, since:)
    names = country.game.countries.pluck(:number, :name).to_h
    cutoff = since.to_i

    items
      .select { |item| item["actor"] == country.number || item["victim"] == country.number }
      .select { |item| item["time"].to_i + item["duration"].to_i >= cutoff }
      .sort_by { |item| item["time"].to_i }
      .filter_map { |item| headline(item, names) }
  end

  # The newest `limit` headlines in the world, whoever they name, oldest first.
  def self.recent(game:, items:, limit:)
    names = game.countries.pluck(:number, :name).to_h

    items
      .sort_by { |item| item["time"].to_i }
      .filter_map { |item| headline(item, names) }
      .last(limit)
  end

  def self.headline(item, names)
    wording = Array(item["story"]).first
    return nil if wording.blank?

    text = if item["action"] == NAME_CHANGE && !names.key?(item["actor"])
      NAME_CHANGE_WORDING
    else
      actor = names.fetch(item["actor"], "Someone")
      "#{actor} #{wording.gsub('%s', names.fetch(item["victim"], "another country"))}"
    end
    text = "#{text} (#{item['times']} times)" if item["times"].to_i > 1

    first_at = Time.zone.at(item["time"].to_i)
    Headline.new(text: text, first_at: first_at, last_at: first_at + item["duration"].to_i)
  end
  private_class_method :headline
end
