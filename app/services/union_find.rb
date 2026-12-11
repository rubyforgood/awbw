# Minimal disjoint-set: clusters ids connected by any shared signal into
# components, so a record linked by one signal to one duplicate and by another
# signal to a second lands in a single group. Used by the dedupe candidate
# finders (organizations, people). Pairs in `apart` (lowest id first) are never linked
# directly, so two such records share a component only when a third links them both.
class UnionFind
  def initialize(ids, apart: [])
    @parent = ids.to_h { |id| [ id, id ] }
    @apart = apart.to_set
    @apart_ids = @apart.flat_map(&:itself).to_set
  end

  def union_all(ids)
    return ids.each { |id| union(ids.first, id) } if ids.count { |id| @apart_ids.include?(id) } < 2

    ids.combination(2) { |pair| union(*pair) unless @apart.include?(pair.minmax) }
  end

  def components
    @parent.keys.group_by { |id| find(id) }.values
  end

  private

  def find(id)
    id = @parent[id] while @parent[id] != id
    id
  end

  def union(a, b)
    @parent[find(a)] = find(b)
  end
end
