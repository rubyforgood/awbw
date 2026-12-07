class RenameReportsToWorkshopMonthlyReports < ActiveRecord::Migration[8.1]
  LEGACY_COLUMNS = {
    owner_id: [ :integer, {} ],
    owner_type: [ :string, {} ],
    workshop_id: [ :integer, {} ],
    workshop_name: [ :string, {} ],
    external_workshop_title: [ :string, {} ],
    rating: [ :integer, { default: 0 } ],
    has_attachment: [ :boolean, { default: false } ],
    adults_first_time: [ :integer, { default: 0 } ],
    adults_ongoing: [ :integer, { default: 0 } ],
    children_first_time: [ :integer, { default: 0 } ],
    children_ongoing: [ :integer, { default: 0 } ],
    teens_first_time: [ :integer, { default: 0 } ],
    teens_ongoing: [ :integer, { default: 0 } ],
    form_file_file_name: [ :string, {} ],
    form_file_content_type: [ :string, {} ],
    form_file_file_size: [ :integer, {} ],
    form_file_updated_at: [ :datetime, { precision: nil } ]
  }.freeze

  def up
    remove_index :reports, [ :type, :date ], name: "index_reports_on_type_and_date", if_exists: true
    remove_index :reports, [ :type, :organization_id ], name: "index_reports_on_type_and_organization_id", if_exists: true
    remove_column :reports, :type if column_exists?(:reports, :type)
    rename_table :reports, :workshop_monthly_reports
    add_index :workshop_monthly_reports, :date unless index_exists?(:workshop_monthly_reports, :date)
    rename_column :report_form_field_answers, :report_id, :workshop_monthly_report_id
    remove_column :assets, :report_id if column_exists?(:assets, :report_id)
    rename_column :workshop_monthly_reports, :other_description, :other_sector_description if column_exists?(:workshop_monthly_reports, :other_description)
    LEGACY_COLUMNS.each_key do |column|
      remove_column :workshop_monthly_reports, column if column_exists?(:workshop_monthly_reports, column)
    end
  end

  def down
    rename_column :workshop_monthly_reports, :other_sector_description, :other_description if column_exists?(:workshop_monthly_reports, :other_sector_description)
    LEGACY_COLUMNS.each do |column, (type, options)|
      add_column :workshop_monthly_reports, column, type, **options if table_exists?(:workshop_monthly_reports) && !column_exists?(:workshop_monthly_reports, column)
    end
    add_index :workshop_monthly_reports, :workshop_id if table_exists?(:workshop_monthly_reports) && !index_exists?(:workshop_monthly_reports, :workshop_id)
    add_column :assets, :report_id, :integer unless column_exists?(:assets, :report_id)
    rename_column :report_form_field_answers, :workshop_monthly_report_id, :report_id if column_exists?(:report_form_field_answers, :workshop_monthly_report_id)
    remove_index :workshop_monthly_reports, :date, if_exists: true
    rename_table :workshop_monthly_reports, :reports if table_exists?(:workshop_monthly_reports)
    add_column :reports, :type, :string unless column_exists?(:reports, :type)
    add_index :reports, [ :type, :date ], name: "index_reports_on_type_and_date" unless index_exists?(:reports, [ :type, :date ])
    add_index :reports, [ :type, :organization_id ], name: "index_reports_on_type_and_organization_id" unless index_exists?(:reports, [ :type, :organization_id ])
  end
end
