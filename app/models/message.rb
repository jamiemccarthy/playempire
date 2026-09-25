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
  include RecordsSeriousMatches

  belongs_to :game
  belongs_to :sender, class_name: "Country"
  has_many :deliveries, class_name: "MessageDelivery", dependent: :destroy
  # The moderation rows are polymorphic across Message and ForumPost so one
  # word list, one report class, and one admin queue serve both (AE2).
  has_many :serious_matches, as: :recordable, dependent: :destroy
  has_many :reports, as: :reportable, dependent: :nullify

  enum :kind, { direct: 0, announce: 1, wall: 2 }

  validates :body, presence: true

  # What the moderation queue labels as the author (AD10, AE2).
  def moderation_author_name = sender&.name.to_s
end
