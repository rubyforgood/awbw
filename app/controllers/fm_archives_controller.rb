class FmArchivesController < ApplicationController
  TABLES = {
    "rolodexes" => { model: FmRolodex, label: "Rolodex" },
    "organizations" => { model: FmOrganization, label: "Organizations" },
    "projects" => { model: FmProject, label: "Projects" },
    "events" => { model: FmEvent, label: "Events" },
    "services" => { model: FmService, label: "Monthly reports (Services)" },
    "personnels" => { model: FmPersonnel, label: "Personnel" },
    "payments" => { model: FmPayment, label: "Payments" },
    "participants" => { model: FmParticipant, label: "Participants" },
    "activities" => { model: FmActivity, label: "Activity" },
    "notes" => { model: FmNote, label: "Notes" },
    "addresses" => { model: FmAddress, label: "Addresses" },
    "phone_numbers" => { model: FmPhoneNumber, label: "Phone numbers" },
    "workshop_logs" => { model: FmWorkshopLog, label: "Workshop logs" },
    "expenditures" => { model: FmExpenditure, label: "Expenditure" },
    "fundings" => { model: FmFunding, label: "Funding" },
    "allocations" => { model: FmAllocation, label: "Allocations" },
    "program_sponsorships" => { model: FmProgramSponsorship, label: "Program sponsorships" },
    "postal_codes" => { model: FmPostalCode, label: "Postal codes" },
    "ancillary_data" => { model: FmAncillaryData, label: "Ancillary data" },
    "art_purchases" => { model: FmArtPurchase, label: "Art purchases" },
    "art_registries" => { model: FmArtRegistry, label: "Art registries" },
    "campaigns" => { model: FmCampaign, label: "Campaigns" },
    "committee_meetings" => { model: FmCommitteeMeeting, label: "Committee meetings" },
    "committee_members" => { model: FmCommitteeMember, label: "Committee members" },
    "committees" => { model: FmCommittee, label: "Committees" },
    "contacts" => { model: FmContact, label: "Contacts" },
    "donor_developers" => { model: FmDonorDeveloper, label: "Donor developers" },
    "email_addresses" => { model: FmEmailAddress, label: "Email addresses" },
    "exhibited_items" => { model: FmExhibitedItem, label: "Exhibited items" },
    "form_fields" => { model: FmFormField, label: "Form fields" },
    "form_letters" => { model: FmFormLetter, label: "Form letters" },
    "forms_lists" => { model: FmFormsList, label: "Forms list" },
    "form_submissions" => { model: FmFormSubmission, label: "Form submissions" },
    "group_members" => { model: FmGroupMember, label: "Group members" },
    "groups" => { model: FmGroup, label: "Groups" },
    "invoices" => { model: FmInvoice, label: "Invoices" },
    "line_items" => { model: FmLineItem, label: "Line items" },
    "match_donations" => { model: FmMatchDonation, label: "Match donations" },
    "people_to_organizations" => { model: FmPeopleToOrganization, label: "People to organizations" },
    "quotations" => { model: FmQuotation, label: "Quotations" },
    "reportings" => { model: FmReporting, label: "Reporting" },
    "solicitations" => { model: FmSolicitation, label: "Solicitations" },
    "volunteers" => { model: FmVolunteer, label: "Volunteers" },
    "workshops" => { model: FmWorkshop, label: "Workshops" }
  }

  # The index's cards, column by column; narrower screens stack the columns in this order.
  TABLE_COLUMNS = [
    [
      { label: "People", icon: "👥", tables: %w[rolodexes] },
      { label: "Organizations & programs", icon: "🏫", tables: %w[organizations projects people_to_organizations personnels] },
      { label: "Contact details", icon: "📇", tables: %w[addresses email_addresses phone_numbers postal_codes] },
      { label: "Contact history", icon: "🗂️", tables: %w[activities contacts notes ancillary_data] }
    ],
    [
      { label: "Events", icon: "📆", tables: %w[events participants volunteers] },
      { label: "Workshops", icon: "🎨", tables: %w[workshops workshop_logs services] },
      { label: "Quotes", icon: "💬", tables: %w[quotations] },
      { label: "Art", icon: "🖼️", tables: %w[art_registries art_purchases exhibited_items] }
    ],
    [
      { label: "Payments & donations", icon: "💳", tables: %w[payments match_donations] },
      { label: "Invoicing", icon: "🧾", tables: %w[invoices line_items] },
      { label: "Donor campaigns", icon: "🤝", tables: %w[campaigns donor_developers solicitations] },
      { label: "Grants & funding", icon: "💰", tables: %w[fundings allocations expenditures program_sponsorships reportings] }
    ],
    [
      { label: "Forms & letters", icon: "📋", tables: %w[forms_lists form_fields form_letters form_submissions] },
      { label: "Committees & groups", icon: "🏛️", tables: %w[committees committee_meetings committee_members groups group_members] }
    ]
  ].freeze
  TABLE_GROUPS = TABLE_COLUMNS.flatten.freeze

  PORTAL_MODELS = [ Person, Organization, Affiliation, Payment, Workshop, Address, ContactMethod, EventRegistration, Grant, GrantPeriod ].freeze

  def index
    authorize! :fm_archive

    @tables = TABLES
    @table_columns = TABLE_COLUMNS
    @selected = params[:table]

    if @selected && (config = TABLES[@selected])
      @model = config[:model]
      @records = @model.order(fm_id: :desc).paginate(page: params[:page], per_page: 50)
    end
  end

  def show
    authorize! :fm_archive

    @selected = params[:table]
    if @selected.present? && (config = TABLES[@selected])
      @record = config[:model].find_by(fm_id: params[:id].to_s.strip)
    else
      @record = TABLES.values.map { |c| c[:model] }.filter_map { |m| m.find_by(fm_id: params[:id].to_s.strip) }.first
    end

    unless @record
      redirect_to fm_archives_path, alert: "No record found with ID '#{params[:id].to_s.strip}'"
      return
    end

    @table_key = @record.class.table_name.delete_prefix("fm_")
    @table_label = TABLES.dig(@table_key, :label)
    load_backlinks
    load_portal_records
    @affiliation_comments = FmAffiliationComments.new(affiliation_rows)
  end

  private

  def affiliation_rows
    @record.listed_records + @backlinks.values.flat_map { |info| info[:records].to_a }
  end

  def load_portal_records
    @portal_records = PORTAL_MODELS
      .select { |model| model.filemaker_archives.include?(@record.class) }
      .flat_map { |model| model.with_filemaker_code(@record.fm_id).to_a }
    @portal_records |= organizations_via_projects if @record.is_a?(FmOrganization)
  end

  # Most orgs carry a project code, reaching their FM organization through Project.OrgID.
  def organizations_via_projects
    project_ids = FmProject.where("data->>'$.OrgID' = ?", @record.fm_id).pluck(:fm_id)
    Organization.with_any_filemaker_code(project_ids).to_a
  end

  def load_backlinks
    @backlinks = {}
    @record.class::HAS_MANY.each do |table, config|
      model = TABLES.values.find { |c| c[:model].table_name == table }&.dig(:model)
      next unless model
      scope = backlink_scope(model, config)
      page_param = "#{table}_page"
      paginated = scope.order(:fm_id).paginate(page: params[page_param], per_page: 50)
      next unless paginated.any?
      @backlinks[config[:label]] = {
        table: table,
        records: paginated,
        page_param: page_param
      }
    end
  end

  # `shared` matches records holding this one's own value for the field, leaving out the ones its
  # cards list; `through` matches those pointing at the records of another table that point here.
  def backlink_scope(model, config)
    return model.where(fm_id: @record.fm_id) if config[:via] == :fm_id
    return shared_scope(model, config[:via]) if config[:shared]
    return model.find_by_data(config[:via], through_ids(config[:through])) if config[:through]

    model.find_by_data(config[:via], @record.fm_id)
  end

  def shared_scope(model, field)
    value = @record.data[field].presence
    return model.none unless value

    model.find_by_data(field, value).where.not(id: @record.listed_records.grep(model).map(&:id))
  end

  def through_ids(table)
    model = TABLES.fetch(table.delete_prefix("fm_"))[:model]
    model.find_by_data(@record.class::HAS_MANY.dig(table, :via), @record.fm_id).pluck(:fm_id)
  end
end
