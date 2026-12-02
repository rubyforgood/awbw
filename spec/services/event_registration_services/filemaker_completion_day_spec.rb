require "rails_helper"

RSpec.describe EventRegistrationServices::FilemakerCompletionDay do
  let(:registered_on) { Date.new(2026, 3, 2) }

  def completion_day(data)
    described_class.call(data, registered_on:)
  end

  it "reads a date written beside completed in the notes" do
    data = { "Notes" => "$50 PAID COMPLETED 4/15/2026", "DateTimeModified" => "5/1/2026 10:00:00 AM" }

    expect(completion_day(data)).to eq([ Date.new(2026, 4, 15), :notes ])
  end

  it "reads a date written before completed in the notes" do
    expect(completion_day({ "Notes" => "PAID. 4/15/2026: completed" })).to eq([ Date.new(2026, 4, 15), :notes ])
  end

  it "ignores a date in the notes that isn't beside completed" do
    data = { "Notes" => "Registered 3/2/2026. PAID COMPLETED", "DateTimeModified" => "5/1/2026 10:00:00 AM" }

    expect(completion_day(data)).to eq([ Date.new(2026, 5, 1), :saved ])
  end

  it "reads the day FileMaker last saved the row when the notes carry no date" do
    data = { "Notes" => "$50 PAID COMPLETED", "DateTimeModified" => "5/1/2026 10:00:00 AM" }

    expect(completion_day(data)).to eq([ Date.new(2026, 5, 1), :saved ])
  end

  it "falls back to the sign-up day when the row was last saved before it" do
    data = { "Notes" => "COMPLETED", "DateTimeModified" => "2/1/2026 10:00:00 AM" }

    expect(completion_day(data)).to eq([ registered_on, :registered ])
  end

  it "falls back to the sign-up day when the row has no readable save day" do
    expect(completion_day({ "Notes" => "COMPLETED" })).to eq([ registered_on, :registered ])
  end

  it "passes over a noted date before the sign-up day" do
    data = { "Notes" => "COMPLETED 1/5/2026", "DateTimeModified" => "5/1/2026 10:00:00 AM" }

    expect(completion_day(data)).to eq([ Date.new(2026, 5, 1), :saved ])
  end

  it "passes over a day after today" do
    tomorrow = Event.program_today + 1
    data = { "Notes" => "COMPLETED #{tomorrow.strftime("%-m/%-d/%Y")}", "DateTimeModified" => tomorrow.strftime("%-m/%-d/%Y") }

    expect(described_class.call(data, registered_on: Event.program_today - 30)).to eq([ Event.program_today - 30, :registered ])
  end
end
