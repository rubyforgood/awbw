module UserServices
  # Logins that share one person — typically left behind by older person merges, which kept
  # both people's logins. A login that can sign in leads each group, most recently
  # updated first, so the deduper suggests keeping the one the person uses.
  class DuplicateFinder
    Group = Struct.new(:key, :label, :records, :reasons, :tier, keyword_init: true)

    def initialize(scope = User.all)
      @scope = scope
    end

    def groups
      shared_person_ids = @scope.where.not(person_id: nil).group(:person_id).having("COUNT(*) > 1").select(:person_id)
      groups = @scope.where(person_id: shared_person_ids).includes(:person, :roles)
        .order(updated_at: :desc, id: :desc)
        .group_by(&:person_id)
        .map do |person_id, records|
          records = records.sort_by.with_index { |user, index| [ user.basic_access? ? 0 : 1, index ] }
          Group.new(key: person_id.to_s, label: records.first.person.full_name.to_s, records: records, reasons: [ "Same person" ])
        end
        .sort_by { |group| group.label.downcase }
      NotDuplicateFilter.new(User).call(groups)
    end
  end
end
