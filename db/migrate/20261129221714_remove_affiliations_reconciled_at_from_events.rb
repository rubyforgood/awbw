class RemoveAffiliationsReconciledAtFromEvents < ActiveRecord::Migration[8.1]
  def up
    remove_column :events, :affiliations_reconciled_at, if_exists: true
  end

  def down
    unless column_exists?(:events, :affiliations_reconciled_at)
      add_column :events, :affiliations_reconciled_at, :datetime, null: true
    end
  end
end
