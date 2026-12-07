class RenameReportsToWorkshopMonthlyReports < ActiveRecord::Migration[8.1]
  def up
    remove_index :reports, [ :type, :date ], name: "index_reports_on_type_and_date", if_exists: true
    remove_index :reports, [ :type, :organization_id ], name: "index_reports_on_type_and_organization_id", if_exists: true
    remove_column :reports, :type if column_exists?(:reports, :type)
    rename_table :reports, :workshop_monthly_reports
    add_index :workshop_monthly_reports, :date unless index_exists?(:workshop_monthly_reports, :date)
    rename_column :report_form_field_answers, :report_id, :workshop_monthly_report_id
    remove_column :assets, :report_id if column_exists?(:assets, :report_id)
  end

  def down
    add_column :assets, :report_id, :integer unless column_exists?(:assets, :report_id)
    rename_column :report_form_field_answers, :workshop_monthly_report_id, :report_id if column_exists?(:report_form_field_answers, :workshop_monthly_report_id)
    remove_index :workshop_monthly_reports, :date, if_exists: true
    rename_table :workshop_monthly_reports, :reports if table_exists?(:workshop_monthly_reports)
    add_column :reports, :type, :string unless column_exists?(:reports, :type)
    add_index :reports, [ :type, :date ], name: "index_reports_on_type_and_date" unless index_exists?(:reports, [ :type, :date ])
    add_index :reports, [ :type, :organization_id ], name: "index_reports_on_type_and_organization_id" unless index_exists?(:reports, [ :type, :organization_id ])
  end
end
