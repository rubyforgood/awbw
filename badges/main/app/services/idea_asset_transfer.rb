# Copies an idea's attachments onto the record it was promoted into. The first
# gallery file becomes the primary asset when the record doesn't have one.
class IdeaAssetTransfer
  def initialize(record:, idea:)
    @record = record
    @idea = idea
  end

  def call
    return unless @idea

    has_primary = @record.primary_asset&.file&.attached?
    @idea.assets.order(:id).each do |asset|
      type = !has_primary && asset.type == "GalleryAsset" ? "PrimaryAsset" : "GalleryAsset"
      has_primary ||= type == "PrimaryAsset"
      @record.assets.build(type: type).file.attach(asset.file.blob)
    end

    @record.save!
  end
end
