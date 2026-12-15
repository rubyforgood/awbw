# One record can answer to more than one FileMaker code — two records that each mapped
# to a FileMaker row get merged, or the archive itself holds several rows for one
# person. The `filemaker_code` column holds them as a sorted, comma-separated list;
# this is the seam for reading and combining them, so nothing compares the whole
# column against a single code. Codes never hold whitespace, so any (tabs, line
# breaks, pasted non-breaking spaces) is dropped.
module FilemakerCoded
  extend ActiveSupport::Concern

  included do
    class_attribute :filemaker_archives, instance_writer: false, default: []

    normalizes :filemaker_code, with: ->(value) { join_filemaker_codes(value) }, apply_to_nil: true
  end

  # Every FileMaker code holds a digit and no spaces, so names and emails skip the
  # code match, which scans the whole table.
  def self.code_shaped?(query)
    query.to_s.match?(/\d/) && !query.to_s.strip.match?(/[[:space:]@]/)
  end

  def filemaker_codes
    self.class.split_filemaker_codes(filemaker_code)
  end

  class_methods do
    # The Fm* archive tables this model's codes point into, checked in order.
    def filemaker_archived_in(*archives)
      self.filemaker_archives = archives
    end

    def with_filemaker_code(code)
      where("FIND_IN_SET(?, REGEXP_REPLACE(#{table_name}.filemaker_code, '[[:space:]]', ''))", strip_filemaker_code(code))
    end

    # Records carrying at least one code that names a row in the given Fm* archive.
    # Matched in Ruby: a comma-separated list can't use the archive's fm_id index in SQL.
    def with_code_in_archive(archive)
      archived = archive.pluck(:fm_id).to_set { |code| code.downcase }
      ids = where.not(filemaker_code: nil).pluck(:id, :filemaker_code).filter_map do |id, codes|
        id if split_filemaker_codes(codes).any? { |code| archived.include?(code.downcase) }
      end
      where(id: ids)
    end

    def with_any_filemaker_code(codes)
      codes.map { |code| with_filemaker_code(code) }.reduce(:or) || none
    end

    def split_filemaker_codes(value)
      value.to_s.split(",").map { |code| strip_filemaker_code(code) }.reject(&:empty?).uniq
    end

    def strip_filemaker_code(code)
      code.to_s.gsub(/[[:space:]]/, "")
    end

    # A single normalized column value from any mix of code strings/lists.
    def join_filemaker_codes(*values)
      values.flatten.flat_map { |value| split_filemaker_codes(value) }.uniq.sort.join(", ").presence
    end
  end
end
