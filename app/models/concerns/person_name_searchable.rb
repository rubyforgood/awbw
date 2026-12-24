module PersonNameSearchable
  extend ActiveSupport::Concern

  # Space-insensitive, first/last (and legal first) in either order, or each name alone.
  PERSON_NAME_SQL = <<~SQL.squish
    LOWER(REPLACE(CONCAT(people.first_name, people.last_name), ' ', '')) LIKE :needle
    OR LOWER(REPLACE(CONCAT(people.last_name, people.first_name), ' ', '')) LIKE :needle
    OR LOWER(REPLACE(CONCAT(people.legal_first_name, people.last_name), ' ', '')) LIKE :needle
    OR LOWER(REPLACE(CONCAT(people.last_name, people.legal_first_name), ' ', '')) LIKE :needle
    OR LOWER(REPLACE(people.first_name, ' ', '')) LIKE :needle
    OR LOWER(REPLACE(people.legal_first_name, ' ', '')) LIKE :needle
    OR LOWER(REPLACE(people.last_name, ' ', '')) LIKE :needle
  SQL
  PERSON_NAME_OR_REQUESTED_SQL = "(#{PERSON_NAME_SQL}) OR people.id IN (:requesters)".freeze

  class_methods do
    def by_person_name(query, with_requests: false)
      return all if query.blank?

      needle = "%#{sanitize_sql_like(query.to_s.strip.downcase)}%"
      matches = joins(person_name_join)
      return matches.where(PERSON_NAME_SQL, needle:) unless with_requests

      matches.where(PERSON_NAME_OR_REQUESTED_SQL, needle:, requesters: Person.on_file_or_requested_name_email(query).select(:id))
    end

    def person_name_join = :person
  end
end
