module FundersHelper
  # Monogram backdrops for people and funders with no photo, picked by id so a face keeps its color.
  MONOGRAM_GRADIENTS = [
    "from-brand-green-600 to-brand-green-900",
    "from-brand-orange-500 to-brand-magenta-800",
    "from-brand-navy-600 to-brand-purple-900",
    "from-brand-yellow-400 to-brand-orange-600",
    "from-brand-magenta-600 to-brand-purple-900",
    "from-brand-green-500 to-brand-navy-800"
  ].freeze

  FUNDER_ONLY_CHIP = "bg-brand-yellow-100 text-brand-yellow-900 ring-brand-yellow-300 inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-xs font-semibold ring-1".freeze
  PUBLIC_CHIP = "bg-brand-green-100 text-brand-green-800 ring-brand-green-200 inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-xs font-semibold ring-1".freeze
  EYEBROW = "text-brand-green-700 text-xs font-bold tracking-[0.2em] uppercase".freeze

  def monogram_gradient(record)
    MONOGRAM_GRADIENTS[record.id.to_i % MONOGRAM_GRADIENTS.size]
  end

  def monogram(name)
    name.to_s.split.first(2).filter_map { |word| word[/[[:alnum:]]/] }.join.upcase
  end

  # People funders show in full: they gave under their own name.
  def funder_display_name(funder)
    funder.is_a?(Person) ? funder.full_name : funder.try(:name)
  end

  def organization_logo(organization)
    organization.logo if organization&.logo&.attached?
  end

  def funder_image(funder)
    image = funder.is_a?(Organization) ? funder.logo : funder.try(:avatar)
    image if image&.attached?
  end

  def funder_kind(funder)
    funder.is_a?(Organization) ? "Organization" : "Individual giver"
  end

  # Their profile photo, else an image from one of their stories.
  def recipient_portrait_image(person, stories)
    return person.avatar if person.avatar.attached?

    stories.map(&:decorate).find { |story| story.display_image != story.default_display_image }&.display_image
  end

  # Where they work: their active job, else the org they facilitate for.
  def recipient_affiliation(person)
    active = person.affiliations.select { |affiliation| affiliation.active? && affiliation.organization }
    active.find(&:job?) || active.find(&:facilitator?)
  end
end
