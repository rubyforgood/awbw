class WorkshopIdeaDecorator < ApplicationDecorator
  include ::OrganizationLinkable

  BODY_LABELS = {
    objective: "Objective",
    materials: "Materials",
    optional_materials: "Optional materials",
    setup: "Setup",
    introduction: "Introduction",
    opening_circle: "Opening circle",
    demonstration: "Demonstration",
    warm_up: "Warm up",
    visualization: "Visualization",
    creation: "Creation",
    closing: "Closing",
    notes: "Notes",
    tips: "Tips",
    extra_field: "Extra field"
  }.freeze

  # The written sections that have content, as [ label, content ] pairs.
  def body_sections
    written_sections(BODY_LABELS)
  end

  def spanish_sections
    written_sections(labels_spanish.slice(*display_spanish_fields))
  end

  def detail(length: nil)
    length ? description&.truncate(length) : description
  end

  def default_display_image
    "workshop_default.jpg"
  end

  def display_spanish_fields
    fields = [
      :objective_spanish, :materials_spanish, :optional_materials_spanish,
      :setup_spanish,
      :introduction_spanish, :demonstration_spanish, :opening_circle_spanish,
      :warm_up_spanish, :visualization_spanish, :creation_spanish,
      :closing_spanish, :notes_spanish, :tips_spanish # :timeframe_spanish,
    ]
    fields
  end

  def labels_spanish
    {
      objective_spanish: "Objectivo",
      materials_spanish: "Materiales",
      optional_materials_spanish: "Materiales Opcionales",
      timeframe_spanish: "Periodo de tiempo",
      setup_spanish: "Preparativos",
      introduction_spanish: "Introducción",
      demonstration_spanish: "Demostración",
      opening_circle_spanish: "Círculo de apertura",
      visualization_spanish: "Visualización",
      warm_up_spanish: "Comenzando",
      creation_spanish: "Creación",
      closing_spanish: "Clausura",
      misc_instructions_spanish: "Instrucciones de misceláneos",
      organization_spanish: "Organización",
      description_spanish: "Descripción",
      notes_spanish: "Notas",
      tips_spanish: "Consejos"
    }
  end

  private

  def written_sections(labels)
    labels.map { |field, label| [ label, public_send(:"rhino_#{field}") ] }.select { |_, content| content.present? }
  end
end
