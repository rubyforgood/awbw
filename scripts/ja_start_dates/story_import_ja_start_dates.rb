# Give job affiliations (JAs) a story import made a start date: the story's submission date.
# The story importer adds an author's JA since PR #2918; PR #3075 dates new ones from the sheet's
# publish date. This dates the ones made before.
#
# Rails console — paste this whole block at once.
# 1. Paste as-is (DRY_RUN = true) and read the report — nothing is written.
# 2. Change DRY_RUN to false and paste again. One transaction. Re-running is a no-op.
#
# In scope: JAs (type job) with no start date and no registration link.
# A JA counts as the import's when it was created within WINDOW of a story's create event whose
# author or co-author is the JA's person at the JA's organization — the importer writes the story
# and the JA in the same request. The story's created_at holds its publish date (the submission date).
#
# Left alone (listed): a story with no publish date (its created_at is the import time), and a JA
# whose start would land after its end. Not matched: counted only.
#
# Audit: <= PER_RECORD_EVENT_LIMIT changes → one update.affiliation Ahoy event each, credited to
# the import user (App settings → Default people). More → one autochange.affiliation summary event.
eval(<<~'STORY_JA_DATES', TOPLEVEL_BINDING)
  DRY_RUN = true
  WINDOW = 2.minutes
  PER_RECORD_EVENT_LIMIT = 100
  SOURCE = "story_import_ja_start_dates"

  user = Setting.import_user or raise "Pick an import user in App settings (Default people) first."

  jas = Affiliation.jobs.where(start_date: nil, event_registration_id: nil).includes(:person, :organization).order(:id).to_a
  people = jas.map(&:person_id).uniq

  stories = Story.where(author_id: people).or(Story.where(co_author_id: people)).where.not(organization_id: nil).to_a
  imported_at = Ahoy::Event.where(name: "create.story", resource_type: "Story", resource_id: stories.map(&:id))
    .group(:resource_id).minimum(:time)
  by_person_org = Hash.new { |h, k| h[k] = [] }
  stories.each do |story|
    at = imported_at[story.id] or next
    [ story.author_id, story.co_author_id ].compact.uniq.each { |person_id| by_person_org[[ person_id, story.organization_id ]] << [ story, at ] }
  end

  buckets = Hash.new { |h, k| h[k] = [] }
  jas.each do |ja|
    story, at = by_person_org[[ ja.person_id, ja.organization_id ]]
      .select { |_, time| (time - ja.created_at).abs <= WINDOW }
      .min_by { |_, time| (time - ja.created_at).abs }
    next buckets[:unmatched] << [ ja, nil, nil ] unless story

    day = story.created_at.utc.to_date
    bucket =
      if (story.created_at - at).abs <= WINDOW then :no_publish_date
      elsif ja.end_date && ja.end_date < day then :ends_before
      else :update
      end
    buckets[bucket] << [ ja, story, (day unless bucket == :no_publish_date) ]
  end

  label = lambda do |ja, story, day|
    "  JA #{ja.id} — person #{ja.person_id} #{ja.person&.name} · org #{ja.organization_id} #{ja.organization&.name} · " \
      "\"#{ja.title}\"#{" · story #{story.id} \"#{story.title}\"" if story}#{" → start #{day}" if day}"
  end

  per_record = buckets[:update].size <= PER_RECORD_EVENT_LIMIT
  updated = []
  failed = []
  unless DRY_RUN
    tracker = Ahoy::Tracker.new(user:)
    if per_record
      Current.user = user
      Current.source = SOURCE
    end
    begin
      ActiveRecord::Base.transaction do
        buckets[:update].each do |ja, story, day|
          saved = Analytics::LifecycleBuffer.tagging(reason: "story_submission_date", story_id: story.id) do
            ja.update(start_date: day, updated_by_id: user.id)
          end
          saved ? updated << [ ja.id, story.id, day ] : failed << [ ja, story, day ]
        end
        unless per_record
          tracker.track("autochange.affiliation", source: SOURCE, reason: "story_submission_date",
                        change: "start_date_set_to_story_submission_date", count: updated.size, changes: updated)
        end
      end
      Analytics::LifecycleBuffer.flush_to(tracker)
    ensure
      Analytics::LifecycleBuffer.store.clear
      Current.reset
    end
  end

  titles = {
    unmatched: "Not matched to a story import (left alone)",
    no_publish_date: "Left alone — the story has no publish date",
    ends_before: "Left alone — ends before the story's submission date",
    update: DRY_RUN ? "WILL SET start date" : "Set start date"
  }
  lines = [ "#{jas.size} undated, unlinked JAs." ]
  titles.each do |key, title|
    lines << "" << "#{title}: #{buckets[key].size}"
    buckets[key].each { |row| lines << label.(*row) } unless key == :unmatched
  end
  if failed.any?
    lines << "" << "Failed to save (an identical JA already exists): #{failed.size}"
    failed.each { |row| lines << label.(*row) }
  end
  lines << ""
  lines << if DRY_RUN
    "#{buckets[:update].size} JAs would get a start date — DRY RUN, nothing written. Set DRY_RUN = false and paste again."
  else
    "#{updated.size} JAs dated, credited to #{user.email}."
  end
  puts lines
STORY_JA_DATES
nil
