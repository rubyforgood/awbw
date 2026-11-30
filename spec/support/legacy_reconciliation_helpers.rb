module LegacyReconciliationHelpers
  # The shape the retired reconcile page left on a row it ended for a training the
  # person didn't complete: ended the day before it, with a note.
  def end_as_legacy_reconciliation(affiliation, event:)
    ends_on = [ event.starts_on - 1.day, affiliation.start_date ].compact.max
    affiliation.update!(end_date: ends_on, inactive: true)
    affiliation.comments.create_as_system!(topic: AffiliationServices::FollowAttendance::RECONCILIATION_TOPIC,
                                           body: "Ended by reconciliation for #{event.title}.")
    affiliation
  end
end
