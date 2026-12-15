module AffiliationServices
  # ADR-0011 layer 4, work addresses (ADR-0010): an address a person's Rolodex card marks as where
  # they work (its worksite, or typed Work) is their organization's. It lands on the org — joining
  # the one there with its code, or the same street and city, else added — and their affiliations
  # there point at it. One the import layers made trades the org's sole address it defaulted to for
  # it; one staff or a training made takes it only when it names none. The worksite goes first, so
  # it's the one they point at. Each affiliation it points gets a comment naming the address it had.
  #
  # The org is the one the address row names, else the one the card names, else the only org they
  # hold affiliations at — always one they're affiliated with. Anything else is skipped with its
  # reason. A rerun changes nothing.
  #
  # Activity: its saves log nothing beyond those comments; the task logs one summary event.
  class LinkWorkAddresses
    include FilemakerValues
    include BatchTransaction

    OUTCOMES = %i[linked unchanged skipped failed].freeze

    attr_reader :results, :skip_reasons

    def unmatched_addresses = @address_attributes.unmatched

    def initialize(progress: nil, dry_run: false)
      @progress = progress
      @dry_run = dry_run
      @results = OUTCOMES.index_with { [] }
      @skip_reasons = Hash.new(0)
      @address_attributes = FmAddressAttributes.new
    end

    def call
      load_indexes
      read = 0
      Current.set(source: nil, user: nil) do
        cards.find_in_batches(batch_size: ImportPersonnel::BATCH_SIZE) do |batch|
          in_batch_transaction do
            ActiveRecord::Base.no_touching { batch.each { |card| link_card(card.preload_contacts(addresses: @addresses, phone_numbers: @no_phones)) } }
          end
          read += batch.size
          @progress&.call(read)
        end
      end
      self
    end

    # Person cards naming a worksite or holding an address typed Work.
    def cards
      worksite = "JSON_UNQUOTE(JSON_EXTRACT(data, '$.WorksiteAddrsID')) NOT IN ('', 'null')"
      FmRolodex.where.not(id: FmRolodex.agency_cards.select(:id))
               .where("#{worksite} OR fm_id IN (?)", work_typed_rolodex_ids)
    end

    private

    def load_indexes
      @people = FilemakerCodeIndex.new(Person)
      @organizations = FilemakerCodeIndex.new(Organization)
      @addresses = FmRolodex.contact_index(FmAddress)
      @no_phones = { by_id: {}, by_rolodex: {} }
      @imported = Affiliation.created_by_personnel_import.pluck(:id).to_set
      @import_user_id = Setting.import_user&.id
    end

    def work_typed_rolodex_ids
      FmAddress.pluck(Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.RolodexID'))"), Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.AddrsType'))"))
               .filter_map { |rolodex_id, type| rolodex_id if contact_type(type, allowed: Address::CONTACT_TYPES) == "work" }.uniq
    end

    def link_card(card)
      work = card.addresses.select { |address| address.persisted? && card.work_address?(address) }
      return if work.empty?
      return skip(card.fm_id, "the card is marked for deletion in FileMaker") if flag?(card.data["Delete"])

      ids = @people.ids(card.fm_id)
      return skip(card.fm_id, ids.empty? ? "person wasn't imported" : "person code is on several people") unless ids.one?

      held = Affiliation.where(person_id: ids.first).distinct.pluck(:organization_id)
      return skip(card.fm_id, "they hold no affiliation") if held.empty?

      pointed = Set.new
      work.sort_by { |address| address.fm_id == card.data["WorksiteAddrsID"] ? 0 : 1 }.each do |fm_address|
        link_address(card, fm_address, ids.first, held, pointed)
      end
    end

    def link_address(card, fm_address, person_id, held, pointed)
      label = "#{card.fm_id} address #{fm_address.fm_id}"
      organization_id = place(fm_address, card, held)
      return skip(label, "names no org they're affiliated with, and they're affiliated with several") unless organization_id

      attributes = @address_attributes.call(fm_address.data, organization: true)
      return skip(label, "no city or state") unless attributes

      address = land(Organization.find(organization_id), fm_address, attributes)
      return failed(address, label) unless address.persisted?
      return record(:unchanged, "#{label}: on org ##{organization_id}; their affiliations there point at an earlier one") unless pointed.add?(organization_id)

      repointed = point(person_id, organization_id, address, "their FileMaker Rolodex card #{card.fm_id}, address #{fm_address.fm_id}")
      return failed(repointed, label) if repointed.is_a?(Affiliation)

      changed = address.previously_new_record? || address.saved_changes? || repointed.positive?
      record(changed ? :linked : :unchanged, "#{label} → address ##{address.id} on org ##{organization_id}, #{repointed} affiliations pointed")
    end

    def place(fm_address, card, held)
      [ fm_address.data["OrgID"], card.data["OrgID"] ].each do |code|
        found = @organizations.ids(code.to_s) & held
        return found.first if found.one?
      end
      held.first if held.one?
    end

    def land(organization, fm_address, attributes)
      address = organization.addresses.find { |candidate| candidate.filemaker_codes.include?(fm_address.fm_id) } ||
                FmAddressAttributes.held(organization.addresses, attributes)
      if address
        address.update(filemaker_code: Address.join_filemaker_codes(address.filemaker_code, fm_address.fm_id))
        return address
      end

      organization.addresses.create(attributes.merge(primary: organization.addresses.none?(&:primary?), filemaker_code: fm_address.fm_id,
                                                     created_by_id: @import_user_id, updated_by_id: @import_user_id))
    end

    # How many affiliations it pointed at the address, or the one that wouldn't save.
    def point(person_id, organization_id, address, origin)
      targets = Affiliation.where(person_id:, organization_id:).includes(:organization_address)
                           .reject { |affiliation| affiliation.organization_address_id == address.id }
                           .select { |affiliation| affiliation.organization_address_id.nil? || @imported.include?(affiliation.id) }
      targets.each do |affiliation|
        previous = affiliation.organization_address
        return affiliation unless affiliation.update(organization_address: address)

        affiliation.comments.create!(topic: PersonnelImportNote::COMMENT_TOPIC, body: point_note(address, origin, previous))
      end
      targets.size
    end

    def point_note(address, origin, previous)
      was = previous ? "#{previous.name.squish} (address ##{previous.id})" : "blank"
      "Address set to #{address.name.squish} (address ##{address.id}) from #{origin}. Was #{was}."
    end

    def skip(label, reason)
      @skip_reasons[reason] += 1
      record(:skipped, "#{label}: #{reason}")
    end

    def failed(model, label)
      record(:failed, "#{label}: #{model.errors.full_messages.to_sentence.presence || "not saved"}")
    end

    def record(outcome, message)
      @results[outcome] << message
      nil
    end
  end
end
