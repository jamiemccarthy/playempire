# Turns the world's news items (EmpireGateway.news) into the headlines that
# name one country, newest last. An item names a country when it is the actor
# or the victim. `story` carries two alternative wordings of the action with
# `%s` standing for the victim; the first is used, so the same item always
# reads the same.
class NewsHeadlines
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

    actor = names.fetch(item["actor"], "Someone")
    text = "#{actor} #{wording.gsub('%s', names.fetch(item["victim"], "another country"))}"
    item["times"].to_i > 1 ? "#{text} (#{item['times']} times)" : text
  end
  private_class_method :headline
end
