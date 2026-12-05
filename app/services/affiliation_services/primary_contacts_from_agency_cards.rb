module AffiliationServices
  # ADR-0011 layer 4, primary contacts: an agency's own Rolodex card names the person to reach
  # there (PrimaryContactID). Their open affiliations at that agency's org turn primary contact
  # on, with a comment naming the card. It only turns the flag on, so a rerun changes nothing. A
  # contact holding nothing open there is listed, not given an affiliation.
  #
  # Activity: its saves log nothing; the task logs one summary event.
  class PrimaryContactsFromAgencyCards
    include FilemakerValues
    include BatchTransaction

    OUTCOMES = %i[turned_on unchanged skipped failed].freeze

    attr_reader :results, :skip_reasons

    def initialize(progress: nil, dry_run: false)
      @progress = progress
      @dry_run = dry_run
      @results = OUTCOMES.index_with { [] }
      @skip_reasons = Hash.new(0)
    end

    def call
      @people = FilemakerCodeIndex.new(Person)
      @organizations = FilemakerCodeIndex.new(Organization)
      read = 0
      Current.set(source: nil, user: nil) do
        cards.find_in_batches(batch_size: ImportPersonnel::BATCH_SIZE) do |batch|
          in_batch_transaction do
            ActiveRecord::Base.no_touching { batch.select(&:agency?).each { |card| link_contact(card) } }
          end
          read += batch.size
          @progress&.call(read)
        end
      end
      self
    end

    def cards
      FmRolodex.agency_cards.where("JSON_UNQUOTE(JSON_EXTRACT(data, '$.PrimaryContactID')) NOT IN ('', 'null')")
    end

    private

    def link_contact(card)
      contact = card.data["PrimaryContactID"].to_s.strip
      label = "#{card.fm_id} contact #{contact}"
      return skip(label, "the card is marked for deletion in FileMaker") if flag?(card.data["Delete"])

      ids = @people.ids(contact)
      return skip(label, ids.empty? ? "contact wasn't imported as a person" : "contact code is on several people") unless ids.one?

      organization_id = place(card, ids.first)
      return skip(label, "no one org carries the agency's code, and they're affiliated with none or several of them") unless organization_id

      open = Affiliation.active_or_pending.where(person_id: ids.first, organization_id:).to_a
      return skip(label, "they hold no open affiliation at the agency's org") if open.empty?

      turned = open.reject(&:primary_contact?)
      return record(:unchanged, label) if turned.empty?

      turned.each { |affiliation| turn_on(affiliation, card, label) }
    end

    # The org the agency card filled (its own code), else the one its OrgID names; when several carry
    # it, the one the contact is affiliated with.
    def place(card, person_id)
      [ card.fm_id, card.data["OrgID"] ].each do |code|
        ids = @organizations.ids(code.to_s)
        next if ids.empty?
        return ids.first if ids.one?

        held = Affiliation.where(person_id:, organization_id: ids).distinct.pluck(:organization_id)
        return held.first if held.one?
      end
      nil
    end

    def turn_on(affiliation, card, label)
      affiliation.primary_contact = true
      return record(:failed, "#{label}: #{affiliation.errors.full_messages.to_sentence.presence || "not saved"}") unless affiliation.save

      affiliation.comments.create!(topic: PersonnelImportNote::COMMENT_TOPIC,
                                   body: "Primary contact: the FileMaker agency card #{card.fm_id} names them as its contact.")
      record(:turned_on, "#{label} → affiliation ##{affiliation.id}")
    end

    def skip(label, reason)
      @skip_reasons[reason] += 1
      record(:skipped, "#{label}: #{reason}")
    end

    def record(outcome, message)
      @results[outcome] << message
      nil
    end
  end
end
