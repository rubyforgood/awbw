module ProfileChangeRequests
  # Records a name change someone just saved on their own profile as an already-resolved request from them.
  # Call right after saving the person.
  class LogNameChange
    NAME_FIELDS = {
      "first_name" => "First name",
      "middle_name" => "Middle name",
      "last_name" => "Last name",
      "legal_first_name" => "Other first name"
    }.freeze
    BLANK = "(blank)".freeze

    def self.call(person:, user:)
      new(person:, user:).call
    end

    def initialize(person:, user:)
      @person = person
      @user = user
    end

    def call
      return if changes.empty?

      @person.profile_change_requests.create!(
        field: ProfileChangeRequest::OTHER_FIELD, details: changes.join("\n"), requested_by: @user,
        status: "resolved", resolution_method: "approved", reviewed_at: Time.current
      )
    end

    private

    def changes
      @changes ||= NAME_FIELDS.filter_map do |attribute, label|
        next unless @person.saved_change_to_attribute?(attribute)

        before, after = @person.saved_change_to_attribute(attribute).map { |name| name.presence || BLANK }
        "#{label}: #{before} → #{after}" unless before == after
      end
    end
  end
end
