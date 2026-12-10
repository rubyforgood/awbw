require "rails_helper"

RSpec.describe UnionFind do
  it "clusters ids linked by any shared signal" do
    union = described_class.new([ 1, 2, 3, 4 ])
    union.union_all([ 1, 2 ])
    union.union_all([ 2, 3 ])

    expect(union.components).to contain_exactly([ 1, 2, 3 ], [ 4 ])
  end

  it "doesn't link a pair kept apart" do
    union = described_class.new([ 1, 2 ], apart: [ [ 1, 2 ] ])
    union.union_all([ 2, 1 ])

    expect(union.components).to contain_exactly([ 1 ], [ 2 ])
  end

  it "keeps a pair together when a third id links them both" do
    union = described_class.new([ 1, 2, 3 ], apart: [ [ 1, 2 ] ])
    union.union_all([ 1, 2, 3 ])

    expect(union.components).to contain_exactly([ 1, 2, 3 ])
  end
end
