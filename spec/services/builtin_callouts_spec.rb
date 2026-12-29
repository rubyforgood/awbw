require "rails_helper"

RSpec.describe BuiltinCallouts do
  describe "#build" do
    it "builds the built-ins as unsaved in-memory rows on a new event" do
      event = Event.new

      built = described_class.build(event)

      # No dates on a bare Event, so day_count is 1 and the Day 2 survey is skipped.
      expect(built.map(&:builtin_key)).to contain_exactly(
        "payment", "certificate", "scholarship", "ce_hours",
        "videoconference", "staff", "handouts", "faq",
        "feedback_surveys"
      )
      expect(built).to all(be_new_record)
      expect(event.registration_ticket_callouts).to match_array(built)
    end

    it "is idempotent — skips keys already present on the association" do
      event = create(:event)
      described_class.seed(event)

      built = described_class.build(event)

      expect(built).to be_empty
      # 8 originals + the single post-event survey built-in.
      expect(event.registration_ticket_callouts.builtin.count).to eq(9)
    end

    it "builds a paid event's Payment card with the W-9 link (subtitle) in memory" do
      w9 = create(:resource, title: "W-9", role: "w9")
      event = Event.new(cost_cents: 5_000)

      described_class.build(event)

      payment = event.registration_ticket_callouts.find { |c| c.builtin_key == "payment" }
      link = payment.registration_ticket_callout_resources.find { |r| r.resource == w9 }
      expect(link).to be_present
      expect(link.subtitle).to eq("AWBW's W-9 tax form for your records")
    end
  end

  describe "#seed" do
    it "materializes the built-in callouts for every event" do
      event = create(:event, cost_cents: 0) # free, no scholarship form, no VC link

      described_class.seed(event)

      keys = event.registration_ticket_callouts.builtin.pluck(:builtin_key)
      expect(keys).to contain_exactly(
        "payment", "certificate", "scholarship", "ce_hours",
        "videoconference", "staff", "handouts", "faq",
        "feedback_surveys"
      )
    end

    it "seeds callouts in canonical ticket order" do
      form = create(:form)
      event = create(:event, facilitator_training: true, ce_hours_offered: 6,
        videoconference_url: "https://example.com/z")
      event.event_forms.create!(form:, role: "scholarship")

      described_class.seed(event)

      expect(event.registration_ticket_callouts.ordered.map(&:builtin_key)).to eq(
        %w[payment scholarship ce_hours videoconference staff handouts certificate faq feedback_surveys]
      )
    end

    it "seeds the Videoconference card with a drip date a week before start" do
      pacific = Time.find_zone(Event::PROGRAM_ZONE)
      event = create(:event, start_date: pacific.local(2026, 9, 10, 9), end_date: pacific.local(2026, 9, 12, 17))
      described_class.seed(event)

      vc = event.registration_ticket_callouts.find_by(builtin_key: "videoconference")
      expect(vc).to be_present
      expect(vc.display_from).to eq(pacific.local(2026, 9, 3, 9))
      expect(vc.hidden).to be(true) # non-training: hidden by default
    end

    it "hides every callout by default, regardless of facilitator training" do
      non_training = create(:event, cost_cents: 0)
      training = create(:event, :publicly_visible, facilitator_training: true, cost_cents: 100,
        videoconference_url: "https://example.com/vc")

      described_class.seed(non_training)
      described_class.seed(training)

      [ non_training, training ].each do |event|
        event.registration_ticket_callouts.builtin.each do |callout|
          expect(callout.hidden).to be(true), "expected #{callout.builtin_key} hidden by default"
        end
      end
    end

    it "links the W-9 to the Payment card as a removable resource on paid events" do
      w9 = create(:resource, title: "W-9", role: "w9")
      event = create(:event) # paid by factory, so the W-9 seeds

      described_class.seed(event)

      payment = event.registration_ticket_callouts.find_by(builtin_key: "payment")
      expect(payment.resources).to eq([ w9 ])
    end

    it "links the W-9 to the Payment card on a free event too (dormant until it's priced)" do
      w9 = create(:resource, title: "W-9", role: "w9")
      event = create(:event, facilitator_training: true, cost_cents: 0)

      described_class.seed(event)

      payment = event.registration_ticket_callouts.find_by(builtin_key: "payment")
      expect(payment).to be_present
      # The link is always present; the payment surface (and this document) only
      # renders once the event has a cost, so free→paid needs no backfill.
      expect(payment.resources).to eq([ w9 ])
    end

    it "links the signatures record to the Certificate card as a removable resource" do
      signatures = create(:resource, role: "training_signatures")
      event = create(:event)

      described_class.seed(event)

      certificate = event.registration_ticket_callouts.find_by(builtin_key: "certificate")
      expect(certificate.resources).to eq([ signatures ])
    end

    it "leaves the Certificate card unlinked when the signatures record isn't seeded" do
      event = create(:event)

      described_class.seed(event)

      certificate = event.registration_ticket_callouts.find_by(builtin_key: "certificate")
      expect(certificate.resources).to be_empty
    end

    it "seeds CE hours with its default title and no content" do
      event = create(:event)

      described_class.seed(event)

      ce = event.registration_ticket_callouts.find_by(builtin_key: "ce_hours")
      expect(ce.title).to eq("CE hours")
      expect(ce.description).to be_blank
      # A freshly-seeded card matches its default.
      expect(described_class.customized?(ce)).to be(false)
    end

    it "seeds Handouts as a content callout" do
      event = create(:event)

      described_class.seed(event)

      handouts = event.registration_ticket_callouts.find_by(builtin_key: "handouts")
      expect(handouts.behavioral_builtin?).to be(false)
    end

    it "reports whether a materialized callout has been customized" do
      event = create(:event, facilitator_training: true)
      described_class.seed(event)
      faq = event.registration_ticket_callouts.find_by(builtin_key: "faq")

      expect(described_class.customized?(faq)).to be(false)

      faq.update!(title: "Our questions")
      expect(described_class.customized?(faq)).to be(true)

      described_class.reset(faq)
      expect(described_class.customized?(faq.reload)).to be(false)
    end

    it "treats a changed drip display date as customized" do
      event = create(:event, facilitator_training: true)
      described_class.seed(event)
      faq = event.registration_ticket_callouts.find_by(builtin_key: "faq")

      expect(described_class.customized?(faq)).to be(false)

      faq.update!(display_from: Date.new(2026, 8, 1))
      expect(described_class.customized?(faq)).to be(true)

      described_class.reset(faq)
      expect(described_class.customized?(faq.reload)).to be(false)
    end

    it "derives the videoconference drip date the same in every viewer's zone, even across DST" do
      event = create(:event, start_date: Time.utc(2026, 11, 3, 17), end_date: Time.utc(2026, 11, 4, 1))
      Time.use_zone("UTC") { described_class.seed(event) }
      videoconference = event.registration_ticket_callouts.find_by(builtin_key: "videoconference")

      Time.use_zone("Eastern Time (US & Canada)") do
        expect(described_class.customized?(Event.find(event.id).registration_ticket_callouts.find(videoconference.id))).to be(false)
      end
      expect(videoconference.display_from).to eq(Time.find_zone(Event::PROGRAM_ZONE).local(2026, 10, 27, 9))
    end

    it "seeds the FAQ card with the default training content" do
      event = create(:event)

      described_class.seed(event)

      faq = event.registration_ticket_callouts.find_by(builtin_key: "faq")
      expect(faq.description).to include("Who is this training designed for?")
      expect(faq.callout_type).to eq("reference")
    end

    it "quotes the current annual membership fee in the FAQ" do
      Setting.current.update!(annual_membership_cents: 4500)
      event = create(:event)

      described_class.seed(event)

      faq = event.registration_ticket_callouts.find_by(builtin_key: "faq")
      expect(faq.description).to include("annual membership fee of $45")
    end

    it "links the handout worksheet resources in display order" do
      first = create(:resource, role: "training_handouts")
      second = create(:resource, role: "training_workshop_worksheets")
      event = create(:event)

      described_class.seed(event)

      handouts = event.registration_ticket_callouts.find_by(builtin_key: "handouts")
      expect(handouts.resources).to eq([ first, second ])
    end

    it "materializes each handout link's default subtitle and page content" do
      resource = create(:resource, role: "aha_moments")
      event = create(:event)

      described_class.seed(event)

      handouts = event.registration_ticket_callouts.find_by(builtin_key: "handouts")
      link = handouts.registration_ticket_callout_resources.find_by(resource:)
      defaults = BuiltinCallouts::HANDOUT_LINK_DEFAULTS["aha_moments"]
      expect(link.subtitle).to eq(defaults[:subtitle])
      expect(link.page_content).to eq(defaults[:page_content])
    end

    it "materializes a legacy title-matched handout's default copy too" do
      create(:resource, title: "Aha Moments")
      event = create(:event)

      described_class.seed(event)

      link = event.registration_ticket_callouts.find_by(builtin_key: "handouts").registration_ticket_callout_resources.first
      expect(link.subtitle).to eq(BuiltinCallouts::HANDOUT_LINK_DEFAULTS["aha_moments"][:subtitle])
    end

    it "flags edited link copy as customized and restores it on reset" do
      create(:resource, title: "Aha Moments")
      event = create(:event)
      described_class.seed(event)
      handouts = event.registration_ticket_callouts.find_by(builtin_key: "handouts")
      expect(described_class.customized?(handouts)).to be(false)

      handouts.registration_ticket_callout_resources.first.update!(subtitle: "Edited")
      expect(described_class.customized?(handouts.reload)).to be(true)

      described_class.reset(handouts)
      expect(described_class.customized?(handouts.reload)).to be(false)
    end

    it "hides Handouts and FAQ by default (no config signal auto-publishes them)" do
      event = create(:event, facilitator_training: true)

      described_class.seed(event)

      expect(event.registration_ticket_callouts.where(builtin_key: %w[handouts faq]).pluck(:hidden)).to all(be(true))
    end

    it "is idempotent and never clobbers an existing built-in callout" do
      event = create(:event, facilitator_training: true)
      described_class.seed(event)
      faq = event.registration_ticket_callouts.find_by(builtin_key: "faq")
      faq.update!(description: "<p>Custom answer.</p>", hidden: true)

      expect { described_class.seed(event) }.not_to change { event.registration_ticket_callouts.count }
      expect(faq.reload.description).to eq("<p>Custom answer.</p>")
      expect(faq.hidden).to be(true)
    end

    it "skips a built-in when the DB unique index rejects a concurrent duplicate" do
      event = create(:event, cost_cents: 0)
      service = described_class.new(event)

      # Simulate the concurrency window: the in-memory existence + uniqueness
      # checks pass, but the unique index on [event_id, builtin_key] rejects the
      # insert because a concurrent request committed the same row first. Fire it
      # for Handouts, mirroring the Honeybadger report.
      original_create = event.registration_ticket_callouts.method(:create!)
      allow(event.registration_ticket_callouts).to receive(:create!) do |attrs|
        raise ActiveRecord::RecordNotUnique, "Duplicate entry" if attrs[:builtin_key] == "handouts"
        original_create.call(attrs)
      end

      expect { service.seed }.not_to raise_error

      keys = event.registration_ticket_callouts.builtin.pluck(:builtin_key)
      expect(keys).to contain_exactly(
        "payment", "certificate", "scholarship", "ce_hours",
        "videoconference", "staff", "faq",
        "feedback_surveys"
      )
    end

    it "appends the built-in callouts after existing custom ones" do
      event = create(:event)
      custom = create(:registration_ticket_callout, event:, title: "Parking")

      described_class.seed(event)

      expect(event.registration_ticket_callouts.ordered.first).to eq(custom)
      expect(event.registration_ticket_callouts.ordered.map(&:builtin_key).compact).to eq(
        %w[payment scholarship ce_hours videoconference staff handouts certificate faq feedback_surveys]
      )
    end
  end

  describe ".reset" do
    it "restores an edited built-in callout's content, resources, and visibility to default" do
      resource = create(:resource, title: "AWBW Training Workshop Worksheets")
      event = create(:event, facilitator_training: true)
      described_class.seed(event)
      faq = event.registration_ticket_callouts.find_by(builtin_key: "faq")
      faq.update!(title: "Custom", description: "<p>Edited</p>", hidden: false)
      faq.resources << resource

      described_class.reset(faq)

      expect(faq.reload.title).to eq("Frequently asked questions")
      expect(faq.description).to include("Who is this training designed for?")
      expect(faq.hidden).to be(true)
      expect(faq.resources).to be_empty
    end

    it "keeps the callout's position when restoring" do
      event = create(:event, facilitator_training: true)
      described_class.seed(event)
      faq = event.registration_ticket_callouts.find_by(builtin_key: "faq")
      original_position = faq.position

      described_class.reset(faq)

      expect(faq.reload.position).to eq(original_position)
    end

    it "leaves a custom callout untouched" do
      callout = create(:registration_ticket_callout, title: "Parking", builtin_key: nil)

      expect { described_class.reset(callout) }.not_to change { callout.reload.title }
    end
  end

  describe "the feedback surveys built-in" do
    def seed_survey_templates
      FormBuilderService.new(name: "Day 1 Survey", sections: [ :day_1_survey ], role: "day_1_survey").call
      FormBuilderService.new(name: "Day 2 Survey", sections: [ :day_2_survey ], role: "day_2_survey").call
      FormBuilderService.new(name: "Post-Event Survey", sections: [ :post_event_feedback ], role: "post_event_survey").call
      FormBuilderService.new(name: "Post-Training Recipients Survey", sections: [ :recipient_survey ], role: "recipient_survey").call
    end

    it "seeds a single Feedback surveys callout" do
      event = create(:event)

      described_class.seed(event)

      expect(event.registration_ticket_callouts.pluck(:builtin_key)).to include("feedback_surveys")
    end

    it "links the Day 1 and overall surveys but omits Day 2 on a one-day event (recipients survey lives on the scholarship callout)" do
      seed_survey_templates
      event = create(:event, start_date: Time.zone.local(2026, 9, 10, 9), end_date: Time.zone.local(2026, 9, 10, 17))

      described_class.seed(event)

      callout = event.registration_ticket_callouts.find_by(builtin_key: "feedback_surveys")
      expect(callout.forms.map(&:name)).to contain_exactly("Day 1 Survey", "Post-Event Survey")
    end

    it "finds each survey by its role, so a renamed form is still linked" do
      seed_survey_templates
      Form.find_by!(role: "day_1_survey").update!(name: "Day 1 evaluation")
      event = create(:event, start_date: Time.zone.local(2026, 9, 10, 9), end_date: Time.zone.local(2026, 9, 10, 17))

      described_class.seed(event)

      callout = event.registration_ticket_callouts.find_by(builtin_key: "feedback_surveys")
      expect(callout.forms.map(&:name)).to contain_exactly("Day 1 evaluation", "Post-Event Survey")
    end

    it "drips each day's survey on that program-zone day regardless of the viewer's zone" do
      seed_survey_templates
      pacific = Time.find_zone(Event::PROGRAM_ZONE)
      event = create(:event, start_date: pacific.local(2026, 9, 10, 9), end_date: pacific.local(2026, 9, 11, 17))

      Time.use_zone("UTC") { described_class.seed(event) }

      callout = event.registration_ticket_callouts.find_by(builtin_key: "feedback_surveys")
      day_1 = callout.registration_ticket_callout_forms.find_by(form: Form.survey("day_1_survey"))
      expect(day_1.display_from).to eq(pacific.local(2026, 9, 10, 16, 30))
    end

    it "links the Day 2 form on a multi-day event" do
      seed_survey_templates
      event = create(:event, start_date: Time.zone.local(2026, 9, 10, 9), end_date: Time.zone.local(2026, 9, 11, 17))

      described_class.seed(event)

      callout = event.registration_ticket_callouts.find_by(builtin_key: "feedback_surveys")
      expect(callout.forms.map(&:name)).to contain_exactly("Day 1 Survey", "Day 2 Survey", "Post-Event Survey")
    end

    it "counts event days in the program zone, so a one-day evening event gets no Day 2 survey in UTC" do
      seed_survey_templates
      pacific = Time.find_zone(Event::PROGRAM_ZONE)
      event = create(:event, start_date: pacific.local(2026, 9, 10, 9), end_date: pacific.local(2026, 9, 10, 17, 30))

      Time.use_zone("UTC") { described_class.seed(event) }

      callout = event.registration_ticket_callouts.find_by(builtin_key: "feedback_surveys")
      expect(callout.forms.map(&:name)).to contain_exactly("Day 1 Survey", "Post-Event Survey")
    end

    it "drips each linked evaluation on its own date" do
      seed_survey_templates
      event = create(:event, start_date: Time.zone.local(2026, 9, 10, 9), end_date: Time.zone.local(2026, 9, 11, 17))

      described_class.seed(event)

      callout = event.registration_ticket_callouts.find_by(builtin_key: "feedback_surveys")
      by_name = callout.registration_ticket_callout_forms.includes(:form).index_by { |link| link.form.name }
      expect(by_name["Day 1 Survey"].display_from).to eq(Time.zone.local(2026, 9, 10, 16, 30))
      expect(by_name["Day 2 Survey"].display_from).to eq(Time.zone.local(2026, 9, 11, 16, 30))
    end

    it "links the recipients survey (no drip) onto the scholarship callout" do
      seed_survey_templates
      event = create(:event)

      described_class.seed(event)

      callout = event.registration_ticket_callouts.find_by(builtin_key: "scholarship")
      expect(callout.forms.map(&:name)).to contain_exactly("Post-Training Recipients Survey")
      expect(callout.registration_ticket_callout_forms.first.display_from).to be_nil
    end
  end
end
