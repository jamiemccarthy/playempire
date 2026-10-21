module Empire
  # Reads the world's news (`xdump news`) over the session and pairs each item
  # with its headline wording (`xdump news-chr`).
  #
  # `session` must be the *player's own* session, never a deity's. Empire shows
  # every country the same news (src/lib/commands/xdump.c, `xdvisible`), so the
  # table carries nothing a deity would add; what a player cannot do is read
  # it before leaving sanctuary, which Xdump.decode reports as SanctuaryBlocked.
  #
  # Each item is `actor`, `action`, `victim` (Empire country numbers), `times`,
  # `duration` and `time` (seconds since the epoch of the first occurrence),
  # plus `story`: the two alternative wordings of the action, where `%s` stands
  # for the victim's name. Choosing which country an item names is the caller's
  # job; this returns the whole table.
  module NewsView
    def self.fetch(session)
      catalog = Xdump::Catalog.new { |command| Xdump.raw_text(session.run(command)) }
      decoder = Xdump::Decoder.new(catalog)

      items = Xdump.decode(decoder, session, "news")
      return [] if items.empty?

      story_by_action = Xdump.decode(decoder, session, "news-chr").to_h { |chr| [ chr[:uid], chr[:newstory] ] }
      items.map { |item| item.merge(story: story_by_action.fetch(item[:action], [])) }
    end
  end
end
