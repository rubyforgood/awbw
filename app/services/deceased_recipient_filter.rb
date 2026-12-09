# Mail interceptor: drops addresses that belong only to deceased people, and cancels the send when none remain.
class DeceasedRecipientFilter
  SUPPRESSED_MESSAGE = "Not sent: recipient is deceased".freeze
  RECIPIENT_FIELDS = %i[to cc bcc].freeze

  def self.delivering_email(message)
    blocked = blocked_addresses(RECIPIENT_FIELDS.flat_map { |field| Array(message.public_send(field)) })
    return if blocked.empty?

    RECIPIENT_FIELDS.each do |field|
      addresses = Array(message.public_send(field))
      kept = addresses.reject { |address| blocked.include?(address.downcase) }
      message.public_send("#{field}=", kept.presence) if kept.size < addresses.size
    end
    message.perform_deliveries = false if RECIPIENT_FIELDS.all? { |field| message.public_send(field).blank? }
  end

  def self.blocked?(address)
    address.present? && blocked_addresses([ address ]).any?
  end

  # A shared address still gets mail while any living person or their login uses it.
  def self.blocked_addresses(addresses)
    addresses = addresses.compact_blank.map(&:downcase).uniq
    return Set.new if addresses.empty?

    owners(addresses, deceased: true) - owners(addresses, deceased: false)
  end

  def self.owners(addresses, deceased:)
    people = Person.where(deceased: deceased)
    person_emails = people.where(email: addresses).or(people.where(email_2: addresses)).pluck(:email, :email_2).flatten
    account_owners = deceased ? { deceased: true } : { deceased: [ false, nil ] }
    user_emails = User.left_joins(:person).where(people: account_owners).where(email: addresses).pluck(:email)
    (person_emails + user_emails).compact.map(&:downcase).to_set & addresses.to_set
  end
  private_class_method :owners
end
