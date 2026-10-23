# A claimed country's one free rename.
#
# It exists so a player who picked a name they regret at claim time gets one
# do-over, through the same free path claiming itself uses: the deity's
# `edit`, not the player's own `change` (which the gateway intercepts
# entirely, and which a running game would charge BTUs and money for — a cost
# this app does not yet track). After the free rename is used, changing the
# name again needs that costed in-game path, which is out of scope here.
#
# Same server-then-row ordering as CountryClaim, and the same transaction
# reasoning — a row lock, not rollback protection. One difference: this
# country is already in play, so a crash between the server accepting the new
# name and this row being written would strand its owner rather than merely
# leave a country unclaimed. That window is as small as it is in CountryClaim,
# and this app accepts the same risk there.
class CountryRename
  class Error < StandardError; end

  # The free rename has already been spent on this country.
  class AlreadyUsed < Error; end

  # Empire would not take the name. Its own reason is in the message.
  class NameRejected < Error; end

  attr_reader :country, :name

  def initialize(country:, name:)
    @country = country
    @name = NameFormat.normalize(name)
  end

  def call
    Country.transaction do
      country.lock!
      raise AlreadyUsed, "#{country.name} has already used its one free rename." if country.renamed?

      country.assign_attributes(name: name, renamed_at: Time.current)
      raise NameRejected, country.errors.full_messages.to_sentence unless country.valid?

      begin
        EmpireCountryRename.call(game: country.game, country: country, name: name)
      rescue EmpireCountryRename::Rejected => e
        raise NameRejected, e.message
      end

      country.save!
    end
    country
  end
end
