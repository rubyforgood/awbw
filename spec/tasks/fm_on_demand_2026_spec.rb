require "rails_helper"
require "rake"

RSpec.describe "fm:on_demand_2026" do
  before(:all) do
    Rails.application.load_tasks unless Rake::Task.task_defined?("fm:on_demand_2026")
  end

  after { Current.reset }

  let(:event) do
    create(:event, on_demand: true, facilitator_training: true, start_date: Time.zone.local(2026, 1, 1),
                   end_date: Time.zone.local(2026, 12, 31), registration_close_date: Time.zone.local(2026, 12, 31))
  end
  let!(:completed_person) { create(:person, filemaker_code: "50001") }
  let!(:registered_person) { create(:person, filemaker_code: "50002") }

  before do
    Setting.create!(import_user: create(:user))
    FmEvent.create!(fm_id: "E4014", data: { "Year" => "2026", "Title" => "On-demand 2026" })
    FmParticipant.create!(fm_id: "P90001", data: { "EventID" => "E4014", "ParticipantID" => "50001", "Notes" => "$50 PAID COMPLETED",
                                                   "DateEntered" => "3/2/2026", "DateTimeModified" => "5/1/2026 10:00:00 AM" })
    FmParticipant.create!(fm_id: "P90002", data: { "EventID" => "E4014", "ParticipantID" => "50002", "Notes" => "$50 PAID",
                                                   "DateEntered" => "3/2/2026", "DateTimeModified" => "5/1/2026 10:00:00 AM" })
  end

  def run_task(dry_run: false)
    ENV["DRY_RUN"] = dry_run.to_s
    ENV["EVENT_ID"] = event.id.to_s
    output = StringIO.new
    original_stdout = $stdout
    $stdout = output
    Rake::Task["fm:on_demand_2026"].reenable
    Rake::Task["fm:on_demand_2026"].invoke
    output.string
  rescue SystemExit => e
    raise "fm:on_demand_2026 aborted: #{e.message}"
  ensure
    $stdout = original_stdout
    ENV.delete("DRY_RUN")
    ENV.delete("EVENT_ID")
  end

  def registration_of(person)
    EventRegistration.find_by(event:, registrant: person)
  end

  it "dates a completed row to when FileMaker recorded it, and leaves the rest unmarked" do
    run_task

    expect(registration_of(completed_person)).to have_attributes(status: "attended", marked_attended_on: Date.new(2026, 5, 1))
    expect(registration_of(registered_person)).to have_attributes(status: "registered", marked_attended_on: nil)
  end

  it "tallies where each completion day came from" do
    expect(run_task(dry_run: true)).to include("Completion days for new attended registrations:",
                                               "1 from the day FileMaker last saved the row")
    expect(EventRegistration.count).to eq(0)
  end

  it "keeps the day already set when rerun" do
    run_task
    registration = registration_of(completed_person)
    registration.update!(marked_attended_on: Date.new(2026, 4, 20))

    output = run_task

    expect(registration.reload.marked_attended_on).to eq(Date.new(2026, 4, 20))
    expect(output).to include("completed: archive 2026-05-01 (from the day FileMaker last saved the row), portal 2026-04-20")
  end
end
