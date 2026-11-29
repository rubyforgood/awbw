module LegacyReconciliationHelpers
  # The shape reconciliation left on an older row when it still ended those for a
  # training the person didn't complete: ended the day before it, with a note.
  def end_as_legacy_reconciliation(affiliation, event:)
    ends_on = [ event.starts_on - 1.day, affiliation.start_date ].compact.max
    affiliation.update!(end_date: ends_on, inactive: true)
    affiliation.comments.create_as_system!(topic: AffiliationServices::ReconcilePerson::COMMENT_TOPIC,
                                           body: "Ended by reconciliation for #{event.title}.")
    affiliation
  end
end
