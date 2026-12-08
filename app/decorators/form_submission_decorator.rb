class FormSubmissionDecorator < ApplicationDecorator
  delegate_all

  # What linking an organization from this submission's editor does, mirroring
  # FormSubmissionsController#link_and_report.
  def link_organization_effects
    registration = event_registration_for_link
    OrganizationServices::LinkSubmittedOrganization.effects(
      record_noun: "submission", person: object.person, scenario: link_scenario,
      position: org_entry[:position], registration: registration,
      awaiting_attendance: registration&.event&.facilitator_training? && !registration.attended?
    ) + [ ("Replaces the organization's saved website, type, work address, and phone with this submission's answers — reapply any newer edits afterward" if org_profile_answers?) ].compact
  end

  def org_profile_answers?
    org_entry.values_at(:website, :organization_type, :phone).any?(&:present?) || org_entry[:address].to_h.values.any?(&:present?)
  end

  # The payer's display name/email. Prefer the linked person's account; fall
  # back to what the payer typed on the form — bulk-payment payers routinely
  # have no account, so `person` is nil — then a neutral placeholder for the name.
  def payer_name
    return h.person_name(object.person) if object.person
    typed_payer_name || "Anonymous payer"
  end

  # The payer-facing ticket shows this in preference to the account, since a
  # signed-in facilitator can submit on someone else's behalf — `person` is then
  # the facilitator, not the payer whose name is on the form.
  def typed_payer_name
    [ answers_by_identifier["first_name"], answers_by_identifier["last_name"] ].compact_blank.join(" ").presence
  end

  def unidentified_anonymous?
    object.form.anonymous? && object.person.nil?
  end

  def created_by_someone_else?
    creator = object.created_by
    return false unless creator
    return false if unidentified_anonymous?

    creator.person_id.nil? || creator.person_id != object.person_id
  end

  def payer_email
    return object.person.preferred_email if object.person
    answers_by_identifier["primary_email"].presence
  end

  def matched_attendees(event_registrations)
    object.bulk_payment_attendees.map do |attendee|
      first = attendee["first_name"]&.strip
      last = attendee["last_name"]&.strip
      email = attendee["email"]&.strip

      first_variants = first.present? ? NicknameMap.variants_for(first).to_set : Set.new
      normalized_last = last.present? ? NicknameMap.normalize(last) : nil

      matches = event_registrations.select do |reg|
        person = reg.registrant
        next false unless person

        first_matches = first_variants.include?(NicknameMap.normalize(person.first_name))
        last_matches = normalized_last.present? &&
                       NicknameMap.normalize(person.last_name) == normalized_last
        email_matches = email.present? && (
          person.email&.downcase == email.downcase ||
          person.email_2&.downcase == email.downcase
        )

        (first_matches && last_matches) || email_matches
      end

      { first_name: first, last_name: last, email: email, matches: matches }
    end
  end
end
