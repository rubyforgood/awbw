# Drops pairs an admin marked "Not duplicates" from groups whose records all match each
# other (same name, same person). Finders that chain several signals leave marked pairs
# unlinked in UnionFind instead.
class NotDuplicateFilter
  def initialize(model_class)
    @model_class = model_class
  end

  def call(groups)
    pairs = NotDuplicatePair.id_pairs_for(@model_class)
    return groups if pairs.empty?

    groups.flat_map { |group| split(group, pairs) }
  end

  private

  def split(group, pairs)
    ids = group.records.map(&:id)
    union = UnionFind.new(ids, apart: pairs)
    union.union_all(ids)

    union.components.filter_map do |component|
      next if component.size < 2

      group.dup.tap { |part| part.records = group.records.select { |record| component.include?(record.id) } }
    end
  end
end
