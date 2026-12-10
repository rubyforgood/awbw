require "set"

module WorkshopServices
  # Surfaces likely-duplicate workshops for the deduper's candidate list.
  # Clusters workshops by normalized title and by title minus punctuation, then
  # annotates each cluster with why it was flagged. Deliberately conservative:
  # workshops that are genuine variations of one another live as separate records
  # linked through workshop_variations, so only near-identical titles cluster —
  # not a shared theme word.
  class DuplicateFinder
    Group = Struct.new(:key, :label, :records, :reasons, :tier, keyword_init: true)

    # Just the matched columns of every workshop — full records load only for grouped workshops.
    Candidate = Struct.new(:id, :title)

    def initialize(scope = Workshop.all)
      @scope = scope
      @workshops = scope.pluck(:id, :title).map { |values| Candidate.new(*values) }
    end

    def groups
      by_id = @scope.where(id: components.flatten).includes(:windows_type, :author).index_by(&:id)
      components.filter_map do |ids|
        records = ids.sort.filter_map { |id| by_id[id] }
        next if records.size < 2

        Group.new(
          key: records.map(&:id).join("-"),
          label: records.first.title.to_s,
          records: records,
          reasons: reasons_for(records)
        )
      end.sort_by { |group| group.label.to_s.downcase }
    end

    def group_count = components.size

    private

    def components
      @components ||= begin
        union = UnionFind.new(@workshops.map(&:id), apart: NotDuplicatePair.id_pairs_for(Workshop))
        cluster(union) { |workshop| [ normalized_title(workshop).presence ].compact }
        cluster(union) { |workshop| [ alnum_title(workshop).presence ].compact }
        union.components.select { |ids| ids.size > 1 }
      end
    end

    def cluster(union)
      buckets = Hash.new { |hash, key| hash[key] = [] }
      @workshops.each do |workshop|
        yield(workshop).each { |key| buckets[key] << workshop.id }
      end
      buckets.each_value { |ids| union.union_all(ids) if ids.size > 1 }
    end

    def reasons_for(records)
      reasons = []
      normalized = records.map { |workshop| normalized_title(workshop) }.uniq
      reasons << "Same title" if normalized.size == 1
      reasons << "Same title aside from punctuation" if normalized.size > 1
      reasons
    end

    def normalized_title(workshop)
      workshop.title.to_s.downcase.squish
    end

    def alnum_title(workshop)
      workshop.title.to_s.downcase.gsub(/[^a-z0-9 ]/, " ").squish
    end
  end
end
