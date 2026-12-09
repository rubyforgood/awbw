# Grants and other funding sources.
#
# FileMaker source: prj_FND__FundingviaTempID (Funding.csv, 1,391 rows).
# Fields below live in the `data` JSON column, except the primary key, which
# the import lifts into `fm_id`. FileMaker's zc*/zg*/zs* calc, global and
# summary fields are imported too but left out here — nothing reads them.
#
#   RecordID           PK, e.g. F1581
#   FunderID           FK → FmRolodex
#   ProgramScope
#   GeographicScope
#   ScopeGranted
#   Status
#   Category
#   GrantType
#   Source
#   Active
#   NonAllocated
#   Purpose
#   Notes
#   NameTemp
#   Submission
#   RequestAmount
#   AmountGranted
#   GeneralBudget
#   SupplyBudget
#   ExhibitBudget
#   TrainingsBudgeted
#   CostPerTraining
#   StartDate
#   EndDate
#   Month
#   KeyYearOverride
#   DateReq
#   SubmissionDate
#   FirmDeadline
#   TargetDeadline
#   NotificationDate
#   NotifyDateEst
#   ReportDueDate
#   ReportDescription
#   ReportIn
#   DateReportSent
#   ReconciliationDue
#   EnteredBy
#   ModifiedBy
#   Date Entered       field name contains a space
#   DateModified
class FmFunding < ApplicationRecord
  include FmArchive
  FM_KEY_COLUMN = "RecordID"

  FM_LINKS = {
    "FunderID" => "fm_rolodexes"
  }.freeze

  FIELD_GROUPS = {
    "Funding" => %w[NameTemp FunderID Purpose Status Active Category GrantType Source],
    "Scope" => %w[ProgramScope GeographicScope ScopeGranted],
    "Amounts & budget" => %w[RequestAmount AmountGranted NonAllocated GeneralBudget SupplyBudget ExhibitBudget
                             TrainingsBudgeted CostPerTraining],
    "Dates" => %w[StartDate EndDate Month KeyYearOverride],
    "Application" => %w[Submission DateReq SubmissionDate TargetDeadline FirmDeadline NotificationDate NotifyDateEst],
    "Reporting" => %w[ReportDueDate ReportDescription ReportIn DateReportSent ReconciliationDue],
    "Notes" => %w[Notes],
    "Record keeping" => [ "RecordID", "EnteredBy", "Date Entered", "ModifiedBy", "DateModified" ]
  }.freeze

  HAS_MANY = {
    "fm_allocations" => { via: "FundingRecID", label: "Allocations" },
    "fm_program_sponsorships" => { via: "FundingID", label: "Program Sponsorships" },
    "fm_match_donations" => { via: "FundingID", label: "Match Donations" },
    "fm_reportings" => { via: "FundingRecordID", label: "Reporting Obligations" }
  }.freeze

  def name
    granted = fm_dollars("AmountGranted")
    detail = granted ? "#{granted} grant" : fm_words(fm_dollars("RequestAmount"), "funding request")
    fm_phrase(fm_value("NameTemp", "Purpose"), detail)
  end
end
