# A message one country sent to others, stored in Rails. Empire's free-form
# communication commands are intercepted in the gateway (AD1) so the text never
# reaches the server; this table is where it lives instead, with one
# MessageDelivery per recipient carrying that recipient's read state.
#
# `kind` chooses the audience, resolved by MessageDealer at send time:
# direct → the countries named, announce → every country, wall → the sender's
# allies (read live from Empire, see RelationsRead). The recipient list of an
# existing message never changes after it is sent.
class Message < ApplicationRecord
  belongs_to :game
  belongs_to :sender, class_name: "Country"
  has_many :deliveries, class_name: "MessageDelivery", dependent: :destroy
  has_many :serious_matches, dependent: :destroy
  # Reports outlive their message: the report snapshots the text at report
  # time, so deleting the message nulls the reference rather than the report.
  has_many :reports, dependent: :nullify

  enum :kind, { direct: 0, announce: 1, wall: 2 }

  validates :body, presence: true

  # A word from the non-switchable serious list makes the message visible to
  # moderation (AD7). The message itself is kept whole; only its rendering is
  # masked. Recorded in the same transaction so the flag cannot be lost.
  after_create :record_serious_matches

  private

  def record_serious_matches
    Masking.serious_matches(body).uniq.each do |word|
      serious_matches.create!(game: game, word: word)
    end
  end
end
