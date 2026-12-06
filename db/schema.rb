# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_05_145802) do
  create_table "action_text_mentions", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "action_text_rich_text_id", null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.bigint "mentionable_id", null: false
    t.string "mentionable_type", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["action_text_rich_text_id", "mentionable_type", "mentionable_id"], name: "index_at_mentions_on_rich_text_and_mentionable", unique: true
    t.index ["action_text_rich_text_id"], name: "index_action_text_mentions_on_action_text_rich_text_id"
    t.index ["created_by_id"], name: "index_action_text_mentions_on_created_by_id"
    t.index ["mentionable_type", "mentionable_id"], name: "index_action_text_mentions_on_mentionable"
    t.index ["updated_by_id"], name: "index_action_text_mentions_on_updated_by_id"
  end

  create_table "action_text_rich_texts", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "body", size: :long
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.text "plain_text_body"
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "aws_key"
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", precision: nil, null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "addresses", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "address_type"
    t.bigint "addressable_id"
    t.string "addressable_type"
    t.string "city", null: false
    t.string "country"
    t.string "county"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.string "district"
    t.boolean "inactive", default: false, null: false
    t.integer "la_city_council_district"
    t.integer "la_service_planning_area"
    t.integer "la_supervisorial_district"
    t.string "locality"
    t.string "phone"
    t.boolean "primary", default: false, null: false
    t.string "state", null: false
    t.string "street_address", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.string "zip_code", null: false
    t.boolean "invoice_address"
    t.text "filemaker_code"
    t.index ["addressable_type", "addressable_id", "invoice_address"], name: "index_addresses_on_addressable_and_invoice_role"
    t.index ["addressable_type", "addressable_id"], name: "index_addresses_on_addressable"
    t.index ["created_by_id"], name: "index_addresses_on_created_by_id"
    t.index ["updated_by_id"], name: "index_addresses_on_updated_by_id"
  end

  create_table "admins", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "current_sign_in_at", precision: nil
    t.string "current_sign_in_ip"
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "first_name", default: "", null: false
    t.string "last_name", default: "", null: false
    t.datetime "last_sign_in_at", precision: nil
    t.string "last_sign_in_ip"
    t.datetime "remember_created_at", precision: nil
    t.datetime "reset_password_sent_at", precision: nil
    t.string "reset_password_token"
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "updated_at", precision: nil
    t.index ["email"], name: "index_admins_on_email", unique: true
    t.index ["reset_password_token"], name: "index_admins_on_reset_password_token", unique: true
  end

  create_table "affiliations", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.date "end_date"
    t.bigint "event_registration_id"
    t.text "filemaker_code"
    t.boolean "inactive", default: false, null: false
    t.bigint "organization_address_id"
    t.integer "organization_id", null: false
    t.bigint "person_id", null: false
    t.boolean "primary_contact", default: false, null: false
    t.date "start_date"
    t.string "title"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.string "type", null: false
    t.index ["created_by_id"], name: "index_affiliations_on_created_by_id"
    t.index ["event_registration_id"], name: "index_affiliations_on_event_registration_id"
    t.index ["organization_address_id"], name: "index_affiliations_on_organization_address_id"
    t.index ["organization_id"], name: "index_affiliations_on_organization_id"
    t.index ["person_id"], name: "index_affiliations_on_person_id"
    t.index ["title"], name: "index_affiliations_on_title"
    t.index ["type"], name: "index_affiliations_on_type"
    t.index ["updated_by_id"], name: "index_affiliations_on_updated_by_id"
  end

  create_table "age_ranges", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.string "name"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "windows_type_id"
    t.index ["windows_type_id"], name: "index_age_ranges_on_windows_type_id"
  end

  create_table "ahoy_events", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "name"
    t.json "properties"
    t.bigint "resource_id"
    t.string "resource_type"
    t.datetime "time"
    t.bigint "user_id"
    t.bigint "visit_id"
    t.index ["name", "time"], name: "index_ahoy_events_on_name_and_time"
    t.index ["resource_id"], name: "index_ahoy_events_on_resource_id"
    t.index ["resource_type", "resource_id", "time"], name: "index_ahoy_events_on_resource_type_and_resource_id_and_time"
    t.index ["user_id"], name: "index_ahoy_events_on_user_id"
    t.index ["visit_id"], name: "index_ahoy_events_on_visit_id"
  end

  create_table "ahoy_visits", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "app_version"
    t.string "browser"
    t.string "city"
    t.string "country"
    t.string "device_type"
    t.string "ip"
    t.text "landing_page"
    t.float "latitude"
    t.float "longitude"
    t.string "os"
    t.string "os_version"
    t.string "platform"
    t.text "referrer"
    t.string "referring_domain"
    t.string "region"
    t.datetime "started_at"
    t.text "user_agent"
    t.bigint "user_id"
    t.string "utm_campaign"
    t.string "utm_content"
    t.string "utm_medium"
    t.string "utm_source"
    t.string "utm_term"
    t.string "visit_token"
    t.string "visitor_token"
    t.index ["user_id"], name: "index_ahoy_visits_on_user_id"
    t.index ["visit_token"], name: "index_ahoy_visits_on_visit_token", unique: true
    t.index ["visitor_token", "started_at"], name: "index_ahoy_visits_on_visitor_token_and_started_at"
  end

  create_table "allocations", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "allocatable_id", null: false
    t.string "allocatable_type", null: false
    t.integer "amount", default: 0, null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.bigint "reverted_id"
    t.bigint "source_id", null: false
    t.string "source_type", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["allocatable_type", "allocatable_id"], name: "index_allocations_on_allocatable"
    t.index ["allocatable_type", "allocatable_id"], name: "index_allocations_on_allocatable_type_and_allocatable_id"
    t.index ["created_by_id"], name: "index_allocations_on_created_by_id"
    t.index ["reverted_id"], name: "fk_rails_4e7a74eb48"
    t.index ["source_type", "source_id"], name: "index_allocations_on_source"
    t.index ["source_type", "source_id"], name: "index_allocations_on_source_type_and_source_id"
    t.index ["updated_by_id"], name: "index_allocations_on_updated_by_id"
  end

  create_table "answer_options", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.string "name", limit: 2000
    t.integer "position"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_answer_options_on_created_by_id"
    t.index ["updated_by_id"], name: "index_answer_options_on_updated_by_id"
  end

  create_table "assets", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.integer "owner_id"
    t.string "owner_type"
    t.integer "report_id"
    t.string "title"
    t.string "type", default: "PrimaryAsset", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_assets_on_created_by_id"
    t.index ["owner_id"], name: "index_assets_on_owner_id"
    t.index ["owner_type"], name: "index_assets_on_owner_type"
    t.index ["type"], name: "index_assets_on_type"
    t.index ["updated_by_id"], name: "index_assets_on_updated_by_id"
  end

  create_table "attachments", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.string "file_content_type"
    t.string "file_file_name"
    t.integer "file_file_size"
    t.datetime "file_updated_at", precision: nil
    t.integer "owner_id"
    t.string "owner_type"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_attachments_on_created_by_id"
    t.index ["updated_by_id"], name: "index_attachments_on_updated_by_id"
  end

  create_table "banners", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "content", size: :medium
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.datetime "ended_at"
    t.boolean "published", default: false, null: false
    t.boolean "show"
    t.datetime "started_at"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_banners_on_created_by_id"
    t.index ["published"], name: "index_banners_on_published"
    t.index ["updated_by_id"], name: "index_banners_on_updated_by_id"
  end

  create_table "blazer_audits", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.timestamp "created_at", null: false
    t.string "data_source"
    t.bigint "query_id"
    t.text "statement"
    t.integer "user_id"
    t.index ["query_id"], name: "index_blazer_audits_on_query_id"
    t.index ["user_id"], name: "index_blazer_audits_on_user_id"
  end

  create_table "blazer_checks", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "check_type"
    t.datetime "created_at", null: false
    t.integer "creator_id"
    t.text "emails"
    t.datetime "last_run_at"
    t.text "message"
    t.bigint "query_id"
    t.string "schedule"
    t.text "slack_channels"
    t.string "state"
    t.datetime "updated_at", null: false
    t.index ["creator_id"], name: "index_blazer_checks_on_creator_id"
    t.index ["query_id"], name: "index_blazer_checks_on_query_id"
  end

  create_table "blazer_dashboard_queries", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "dashboard_id"
    t.integer "position"
    t.bigint "query_id"
    t.datetime "updated_at", null: false
    t.index ["dashboard_id"], name: "index_blazer_dashboard_queries_on_dashboard_id"
    t.index ["query_id"], name: "index_blazer_dashboard_queries_on_query_id"
  end

  create_table "blazer_dashboards", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "creator_id"
    t.string "name"
    t.datetime "updated_at", null: false
    t.index ["creator_id"], name: "index_blazer_dashboards_on_creator_id"
  end

  create_table "blazer_queries", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "creator_id"
    t.string "data_source"
    t.text "description"
    t.string "name"
    t.text "statement"
    t.string "status"
    t.datetime "updated_at", null: false
    t.index ["creator_id"], name: "index_blazer_queries_on_creator_id"
  end

  create_table "bookmarks", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "bookmarkable_id"
    t.string "bookmarkable_type"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "user_id"
    t.index ["bookmarkable_type", "bookmarkable_id"], name: "index_bookmarks_on_bookmarkable"
    t.index ["user_id"], name: "index_bookmarks_on_user_id"
  end

  create_table "categories", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "category_type_id"
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.text "description"
    t.integer "legacy_id"
    t.string "name"
    t.integer "position", null: false
    t.boolean "published", default: false
    t.integer "story_share_position"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.boolean "story_share_home_section", default: true, null: false
    t.index ["category_type_id", "position"], name: "index_categories_on_category_type_id_and_position", unique: true
    t.index ["category_type_id"], name: "index_categories_on_category_type_id"
    t.index ["created_by_id"], name: "index_categories_on_created_by_id"
    t.index ["story_share_position"], name: "index_categories_on_story_share_position"
    t.index ["updated_by_id"], name: "index_categories_on_updated_by_id"
  end

  create_table "categorizable_items", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "categorizable_id"
    t.string "categorizable_type"
    t.integer "category_id"
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.boolean "is_primary", default: false, null: false
    t.integer "legacy_id"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["categorizable_type", "categorizable_id"], name: "idx_on_categorizable_type_categorizable_id_ccce65d80c"
    t.index ["category_id", "categorizable_type", "categorizable_id"], name: "index_categorizable_items_uniqueness", unique: true
    t.index ["category_id"], name: "index_categorizable_items_on_category_id"
    t.index ["created_by_id"], name: "index_categorizable_items_on_created_by_id"
    t.index ["updated_by_id"], name: "index_categorizable_items_on_updated_by_id"
  end

  create_table "category_types", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.string "display_text"
    t.string "legacy_id"
    t.string "name"
    t.boolean "profile_specific", default: false, null: false
    t.boolean "published", default: false
    t.boolean "story_specific", default: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_category_types_on_created_by_id"
    t.index ["updated_by_id"], name: "index_category_types_on_updated_by_id"
  end

  create_table "ckeditor_assets", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "actual_url"
    t.integer "assetable_id"
    t.string "assetable_type", limit: 30
    t.datetime "created_at", precision: nil, null: false
    t.string "data_content_type"
    t.string "data_file_name", null: false
    t.integer "data_file_size"
    t.integer "height"
    t.string "type", limit: 30
    t.datetime "updated_at", precision: nil, null: false
    t.integer "width"
    t.index ["assetable_type", "assetable_id"], name: "idx_ckeditor_assetable"
    t.index ["assetable_type", "type", "assetable_id"], name: "idx_ckeditor_assetable_type"
  end

  create_table "comments", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "body", null: false
    t.bigint "commentable_id", null: false
    t.string "commentable_type", null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.boolean "flagged", default: false, null: false
    t.string "topic"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["commentable_type", "commentable_id", "created_at"], name: "idx_on_commentable_type_commentable_id_created_at_89c6e27600"
    t.index ["commentable_type", "commentable_id"], name: "index_comments_on_commentable"
    t.index ["created_at"], name: "index_comments_on_created_at"
    t.index ["created_by_id"], name: "index_comments_on_created_by_id"
    t.index ["updated_by_id"], name: "index_comments_on_updated_by_id"
  end

  create_table "community_news", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "author_credit_preference"
    t.bigint "author_id"
    t.text "body"
    t.datetime "created_at", null: false
    t.integer "created_by_id", null: false
    t.boolean "featured"
    t.integer "organization_id"
    t.boolean "publicly_featured", default: false, null: false
    t.boolean "publicly_visible", default: false, null: false
    t.boolean "published"
    t.string "reference_url"
    t.string "title"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id", null: false
    t.integer "windows_type_id"
    t.string "youtube_url"
    t.index ["author_id"], name: "index_community_news_on_author_id"
    t.index ["body"], name: "index_community_news_on_body", type: :fulltext
    t.index ["created_by_id"], name: "index_community_news_on_created_by_id"
    t.index ["organization_id"], name: "index_community_news_on_organization_id"
    t.index ["updated_by_id"], name: "index_community_news_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_community_news_on_windows_type_id"
  end

  create_table "contact_methods", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "address_id"
    t.string "contact_type"
    t.bigint "contactable_id", null: false
    t.string "contactable_type", null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.boolean "inactive", default: false, null: false
    t.string "kind", null: false
    t.boolean "primary", default: false, null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.string "value", null: false
    t.text "filemaker_code"
    t.index ["address_id"], name: "index_contact_methods_on_address_id"
    t.index ["contactable_type", "contactable_id"], name: "index_contact_methods_on_contactable"
    t.index ["created_by_id"], name: "index_contact_methods_on_created_by_id"
    t.index ["updated_by_id"], name: "index_contact_methods_on_updated_by_id"
  end

  create_table "continuing_education_registrations", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "certificate_sent_at"
    t.integer "cost_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.bigint "created_by_id"
    t.bigint "event_registration_id", null: false
    t.decimal "hours", precision: 5, scale: 2, default: "0.0", null: false
    t.bigint "professional_license_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "updated_by_id"
    t.boolean "intends_to_pay", default: false, null: false
    t.datetime "denied_at"
    t.index ["created_by_id"], name: "index_continuing_education_registrations_on_created_by_id"
    t.index ["event_registration_id"], name: "idx_on_event_registration_id_41b5ee2e9c"
    t.index ["professional_license_id"], name: "idx_on_professional_license_id_54fea68922"
    t.index ["updated_by_id"], name: "index_continuing_education_registrations_on_updated_by_id"
  end

  create_table "discounts", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "amount_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.bigint "event_id"
    t.index ["created_by_id"], name: "index_discounts_on_created_by_id"
    t.index ["event_id"], name: "index_discounts_on_event_id"
    t.index ["updated_by_id"], name: "index_discounts_on_updated_by_id"
  end

  create_table "event_attendance_time_entries", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.bigint "event_registration_id", null: false
    t.datetime "signed_in_at", null: false
    t.datetime "signed_out_at"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_event_attendance_time_entries_on_created_by_id"
    t.index ["event_registration_id", "signed_out_at"], name: "index_attendance_entries_on_registration_and_signed_out"
    t.index ["updated_by_id"], name: "index_event_attendance_time_entries_on_updated_by_id"
  end

  create_table "event_forms", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.bigint "event_id", null: false
    t.integer "form_id", null: false
    t.string "role", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_event_forms_on_created_by_id"
    t.index ["event_id", "form_id", "role"], name: "index_event_forms_on_event_id_and_form_id_and_role", unique: true
    t.index ["event_id"], name: "index_event_forms_on_event_id"
    t.index ["form_id"], name: "index_event_forms_on_form_id"
    t.index ["updated_by_id"], name: "index_event_forms_on_updated_by_id"
  end

  create_table "event_registration_checklist_completions", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "completed_at"
    t.integer "completed_by_id"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.bigint "event_registration_id", null: false
    t.string "step", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["completed_by_id"], name: "idx_on_completed_by_id_047522ef9d"
    t.index ["created_by_id"], name: "idx_on_created_by_id_835f34748a"
    t.index ["event_registration_id", "step"], name: "index_checklist_completions_on_registration_and_step", unique: true
    t.index ["event_registration_id"], name: "idx_on_event_registration_id_e5177f655c"
    t.index ["updated_by_id"], name: "idx_on_updated_by_id_045624c914"
  end

  create_table "event_registration_organizations", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.bigint "event_registration_id", null: false
    t.json "form_autofill_changes"
    t.bigint "form_submission_id"
    t.integer "organization_id", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_event_registration_organizations_on_created_by_id"
    t.index ["event_registration_id", "organization_id"], name: "idx_event_reg_orgs_on_registration_and_org", unique: true
    t.index ["event_registration_id"], name: "idx_on_event_registration_id_806bdcd019"
    t.index ["form_submission_id"], name: "index_event_registration_organizations_on_form_submission_id"
    t.index ["organization_id"], name: "index_event_registration_organizations_on_organization_id"
    t.index ["updated_by_id"], name: "index_event_registration_organizations_on_updated_by_id"
  end

  create_table "event_registrations", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "certificate_sent_at"
    t.string "checkout_session_id"
    t.boolean "completed_day_1", default: false, null: false
    t.boolean "completed_day_2", default: false, null: false
    t.boolean "completed_day_3", default: false, null: false
    t.boolean "completed_day_4", default: false, null: false
    t.boolean "completed_day_5", default: false, null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.bigint "event_id"
    t.string "expected_payment_method"
    t.text "fee_note"
    t.string "filemaker_code"
    t.boolean "intends_to_pay", default: false, null: false
    t.boolean "invoice_requested", default: false, null: false
    t.boolean "payment_unresolved"
    t.datetime "post_survey_completed_at"
    t.bigint "registrant_id", null: false
    t.boolean "scholarship_requested", default: false, null: false
    t.boolean "shoutout", default: false, null: false
    t.string "slug"
    t.boolean "someone_else_will_pay", default: false, null: false
    t.string "status", default: "registered", null: false
    t.string "status_before_transfer"
    t.bigint "transferred_from_registration_id"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.boolean "w9_requested", default: false, null: false
    t.date "marked_attended_on"
    t.bigint "returned_to_registration_id"
    t.index ["checkout_session_id"], name: "index_event_registrations_on_checkout_session_id"
    t.index ["created_by_id"], name: "index_event_registrations_on_created_by_id"
    t.index ["event_id"], name: "index_event_registrations_on_event_id"
    t.index ["filemaker_code"], name: "index_event_registrations_on_filemaker_code"
    t.index ["payment_unresolved"], name: "index_event_registrations_on_payment_unresolved"
    t.index ["registrant_id", "event_id"], name: "index_event_registrations_on_registrant_id_and_event_id", unique: true
    t.index ["registrant_id"], name: "index_event_registrations_on_registrant_id"
    t.index ["returned_to_registration_id"], name: "index_event_registrations_on_returned_to_registration_id"
    t.index ["slug"], name: "index_event_registrations_on_slug", unique: true
    t.index ["transferred_from_registration_id"], name: "index_event_registrations_on_transferred_from_registration_id"
    t.index ["updated_by_id"], name: "index_event_registrations_on_updated_by_id"
  end

  create_table "event_staffs", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "bio"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.bigint "event_id", null: false
    t.boolean "expected_to_attend", default: false, null: false
    t.bigint "person_id", null: false
    t.string "title"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_event_staffs_on_created_by_id"
    t.index ["event_id", "person_id"], name: "index_event_staffs_on_event_id_and_person_id", unique: true
    t.index ["event_id"], name: "index_event_staffs_on_event_id"
    t.index ["person_id"], name: "index_event_staffs_on_person_id"
    t.index ["updated_by_id"], name: "index_event_staffs_on_updated_by_id"
  end

  create_table "events", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "abbreviation"
    t.boolean "autoshow_cost", default: true, null: false
    t.boolean "autoshow_date", default: true, null: false
    t.boolean "autoshow_location", default: true, null: false
    t.boolean "autoshow_pre_date_text", default: true, null: false
    t.boolean "autoshow_registration", default: true, null: false
    t.boolean "autoshow_registration_close", default: true, null: false
    t.boolean "autoshow_registration_details", default: false, null: false
    t.boolean "autoshow_time", default: true, null: false
    t.boolean "autoshow_title", default: true, null: false
    t.boolean "autoshow_videoconference_label", default: true, null: false
    t.boolean "autoshow_videoconference_link", default: true, null: false
    t.integer "ce_hours_cost_cents"
    t.decimal "ce_hours_offered", precision: 5, scale: 2
    t.date "ce_hours_request_deadline"
    t.datetime "ce_payment_due_deadline"
    t.date "completion_deadline"
    t.integer "cost_cents"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.text "description"
    t.integer "discount_amount_cents"
    t.string "discount_code"
    t.datetime "end_date", precision: nil
    t.boolean "facilitator_training", default: false, null: false
    t.boolean "featured", default: false, null: false
    t.text "ga4_snippet"
    t.text "gtm_body_snippet"
    t.text "gtm_head_snippet"
    t.string "hint_dates"
    t.string "hint_registration_cost"
    t.string "hint_times"
    t.boolean "inactive", default: true, null: false
    t.integer "location_id"
    t.boolean "on_demand", default: false, null: false
    t.datetime "payment_due_deadline"
    t.string "pre_date_text"
    t.string "pre_title"
    t.boolean "public_registration_enabled", default: false, null: false
    t.boolean "publicly_featured", default: false, null: false
    t.boolean "publicly_visible", default: false, null: false
    t.boolean "published", default: false, null: false
    t.datetime "registration_close_date", precision: nil
    t.text "short_description"
    t.boolean "signed_in_one_click_enabled", default: false, null: false
    t.datetime "start_date", precision: nil
    t.string "template", default: "none", null: false
    t.string "title"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.string "videoconference_label", default: "Virtual event"
    t.string "videoconference_passcode"
    t.string "videoconference_url"
    t.boolean "ce_timesheets_enabled", default: true, null: false
    t.integer "ce_timesheet_opens_offset_minutes", default: -30, null: false
    t.datetime "ce_timesheet_closes_at"
    t.index ["created_by_id"], name: "index_events_on_created_by_id"
    t.index ["facilitator_training"], name: "index_events_on_facilitator_training"
    t.index ["location_id"], name: "index_events_on_location_id"
    t.index ["published"], name: "index_events_on_published"
    t.index ["updated_by_id"], name: "index_events_on_updated_by_id"
  end

  create_table "faqs", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "answer", size: :long
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.boolean "inactive"
    t.integer "position", null: false
    t.boolean "publicly_visible", default: false, null: false
    t.boolean "published", default: false, null: false
    t.string "question"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_faqs_on_created_by_id"
    t.index ["published"], name: "index_faqs_on_published"
    t.index ["updated_by_id"], name: "index_faqs_on_updated_by_id"
  end

  create_table "features", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "action_path"
    t.string "area", null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.string "display_status", default: "user_facing", null: false
    t.string "external_url"
    t.string "name", null: false
    t.integer "pr_number"
    t.text "pro_tips"
    t.boolean "published", default: true, null: false
    t.date "released_on", null: false
    t.text "summary", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["area"], name: "index_features_on_area"
    t.index ["created_by_id"], name: "index_features_on_created_by_id"
    t.index ["display_status"], name: "index_features_on_display_status"
    t.index ["released_on"], name: "index_features_on_released_on"
    t.index ["updated_by_id"], name: "index_features_on_updated_by_id"
  end

  create_table "fm_activities", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "ActivityLogID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_activities_on_fm_id", unique: true
  end

  create_table "fm_addresses", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "AddrsID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_addresses_on_fm_id", unique: true
  end

  create_table "fm_allocations", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "AllocRecID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_allocations_on_fm_id", unique: true
  end

  create_table "fm_ancillary_data", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_ancillary_data_on_fm_id", unique: true
  end

  create_table "fm_art_purchases", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "PurchaseID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_art_purchases_on_fm_id", unique: true
  end

  create_table "fm_art_registries", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "ItemID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_art_registries_on_fm_id", unique: true
  end

  create_table "fm_campaigns", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "CampaignID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_campaigns_on_fm_id", unique: true
  end

  create_table "fm_committee_meetings", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "CtMtgID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_committee_meetings_on_fm_id", unique: true
  end

  create_table "fm_committee_members", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "CMRecID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_committee_members_on_fm_id", unique: true
  end

  create_table "fm_committees", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "CommitteeID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_committees_on_fm_id", unique: true
  end

  create_table "fm_contacts", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "ContactID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_contacts_on_fm_id", unique: true
  end

  create_table "fm_donor_developers", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "DonorDevRecID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_donor_developers_on_fm_id", unique: true
  end

  create_table "fm_email_addresses", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "EmailAddrsID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_email_addresses_on_fm_id", unique: true
  end

  create_table "fm_events", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "EventID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_events_on_fm_id", unique: true
  end

  create_table "fm_exhibited_items", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_exhibited_items_on_fm_id", unique: true
  end

  create_table "fm_expenditures", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "ExpendRecID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_expenditures_on_fm_id", unique: true
  end

  create_table "fm_form_fields", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "FieldNo", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_form_fields_on_fm_id", unique: true
  end

  create_table "fm_form_letters", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "DocID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_form_letters_on_fm_id", unique: true
  end

  create_table "fm_form_submissions", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_form_submissions_on_fm_id", unique: true
  end

  create_table "fm_forms_lists", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "FormID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_forms_lists_on_fm_id", unique: true
  end

  create_table "fm_fundings", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_fundings_on_fm_id", unique: true
  end

  create_table "fm_group_members", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_group_members_on_fm_id", unique: true
  end

  create_table "fm_groups", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "GroupID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_groups_on_fm_id", unique: true
  end

  create_table "fm_invoices", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_invoices_on_fm_id", unique: true
  end

  create_table "fm_line_items", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "ItemID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_line_items_on_fm_id", unique: true
  end

  create_table "fm_match_donations", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_match_donations_on_fm_id", unique: true
  end

  create_table "fm_notes", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "NoteID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_notes_on_fm_id", unique: true
  end

  create_table "fm_organizations", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "OrgID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_organizations_on_fm_id", unique: true
  end

  create_table "fm_participants", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "ParticipantID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_participants_on_fm_id", unique: true
  end

  create_table "fm_payments", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_payments_on_fm_id", unique: true
  end

  create_table "fm_people_to_organizations", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_people_to_organizations_on_fm_id", unique: true
  end

  create_table "fm_personnels", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "PrsnlRecID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_personnels_on_fm_id", unique: true
  end

  create_table "fm_phone_numbers", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "PhoneID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_phone_numbers_on_fm_id", unique: true
  end

  create_table "fm_postal_codes", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "Zipcode", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_postal_codes_on_fm_id", unique: true
  end

  create_table "fm_program_sponsorships", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_program_sponsorships_on_fm_id", unique: true
  end

  create_table "fm_projects", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "ProjectID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_projects_on_fm_id", unique: true
  end

  create_table "fm_quotations", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_quotations_on_fm_id", unique: true
  end

  create_table "fm_reportings", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "ReportID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_reportings_on_fm_id", unique: true
  end

  create_table "fm_rolodexes", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "ID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_rolodexes_on_fm_id", unique: true
  end

  create_table "fm_services", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_services_on_fm_id", unique: true
  end

  create_table "fm_solicitations", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "SolicitationID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_solicitations_on_fm_id", unique: true
  end

  create_table "fm_volunteers", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "VolID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_volunteers_on_fm_id", unique: true
  end

  create_table "fm_workshop_logs", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "RecordID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_workshop_logs_on_fm_id", unique: true
  end

  create_table "fm_workshops", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data", null: false
    t.string "fm_id", null: false
    t.string "fm_key_name", default: "WorkshopID", null: false
    t.datetime "updated_at", null: false
    t.index ["fm_id"], name: "index_fm_workshops_on_fm_id", unique: true
  end

  create_table "footers", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "adult_program"
    t.string "children_program"
    t.datetime "created_at", precision: nil, null: false
    t.string "general_questions"
    t.string "phone"
    t.datetime "updated_at", precision: nil, null: false
  end

  create_table "form_answers", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.integer "form_field_id"
    t.bigint "form_submission_id", null: false
    t.text "question_name_when_answered"
    t.text "submitted_answer"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_form_answers_on_created_by_id"
    t.index ["form_field_id"], name: "index_form_answers_on_form_field_id"
    t.index ["form_submission_id"], name: "index_form_answers_on_form_submission_id"
    t.index ["updated_by_id"], name: "index_form_answers_on_updated_by_id"
  end

  create_table "form_builders", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.text "description", size: :long
    t.string "name"
    t.integer "owner_type"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.integer "windows_type_id"
    t.index ["created_by_id"], name: "index_form_builders_on_created_by_id"
    t.index ["updated_by_id"], name: "index_form_builders_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_form_builders_on_windows_type_id"
  end

  create_table "form_completions", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "person_id", null: false
    t.integer "form_id", null: false
    t.bigint "event_id", null: false
    t.date "completed_on", null: false
    t.index ["event_id"], name: "index_form_completions_on_event_id"
    t.index ["form_id"], name: "index_form_completions_on_form_id"
    t.index ["person_id", "form_id", "event_id"], name: "index_form_completions_on_person_id_and_form_id_and_event_id", unique: true
  end

  create_table "form_field_answer_options", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "answer_option_id"
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.integer "form_field_id"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["answer_option_id"], name: "index_form_field_answer_options_on_answer_option_id"
    t.index ["created_by_id"], name: "index_form_field_answer_options_on_created_by_id"
    t.index ["form_field_id"], name: "index_form_field_answer_options_on_form_field_id"
    t.index ["updated_by_id"], name: "index_form_field_answer_options_on_updated_by_id"
  end

  create_table "form_field_resources", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "form_field_id", null: false
    t.integer "position"
    t.integer "resource_id", null: false
    t.datetime "updated_at", null: false
    t.index ["form_field_id", "resource_id"], name: "index_form_field_resources_on_field_and_resource", unique: true
    t.index ["form_field_id"], name: "index_form_field_resources_on_form_field_id"
    t.index ["resource_id"], name: "index_form_field_resources_on_resource_id"
  end

  create_table "form_fields", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "answer_type"
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.string "field_identifier"
    t.integer "form_id"
    t.text "hint_text"
    t.integer "input_type"
    t.integer "max_characters"
    t.integer "min_words"
    t.text "name"
    t.boolean "one_time", default: false, null: false
    t.integer "parent_id"
    t.integer "position"
    t.boolean "required", default: true
    t.string "section"
    t.integer "status", default: 1
    t.text "subtitle"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.integer "visibility", default: 0, null: false
    t.integer "width", default: 0, null: false
    t.index ["created_by_id"], name: "index_form_fields_on_created_by_id"
    t.index ["field_identifier"], name: "index_form_fields_on_field_identifier"
    t.index ["form_id"], name: "index_form_fields_on_form_id"
    t.index ["section"], name: "index_form_fields_on_section"
    t.index ["updated_by_id"], name: "index_form_fields_on_updated_by_id"
  end

  create_table "form_submissions", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.bigint "event_id"
    t.integer "form_id", null: false
    t.json "metadata"
    t.bigint "person_id"
    t.string "role"
    t.string "slug"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_form_submissions_on_created_by_id"
    t.index ["event_id"], name: "index_form_submissions_on_event_id"
    t.index ["form_id"], name: "index_form_submissions_on_form_id"
    t.index ["person_id"], name: "index_form_submissions_on_person_id"
    t.index ["slug"], name: "index_form_submissions_on_slug", unique: true
    t.index ["updated_by_id"], name: "index_form_submissions_on_updated_by_id"
  end

  create_table "forms", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.integer "form_builder_id"
    t.text "header"
    t.string "name"
    t.integer "owner_id"
    t.string "owner_type"
    t.boolean "published", default: false, null: false
    t.string "role"
    t.json "sections"
    t.string "slug"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.boolean "anonymous", default: false, null: false
    t.index ["created_by_id"], name: "index_forms_on_created_by_id"
    t.index ["form_builder_id"], name: "index_forms_on_form_builder_id"
    t.index ["slug"], name: "index_forms_on_slug", unique: true
    t.index ["updated_by_id"], name: "index_forms_on_updated_by_id"
  end

  create_table "grant_periods", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "grant_id", null: false
    t.integer "amount_cents", default: 0, null: false
    t.date "starts_on"
    t.date "ends_on"
    t.date "funds_received_on"
    t.date "funds_allocation_deadline"
    t.text "eligibility_criteria"
    t.text "tasks"
    t.integer "created_by_id"
    t.integer "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_grant_periods_on_created_by_id"
    t.index ["grant_id"], name: "index_grant_periods_on_grant_id"
    t.index ["updated_by_id"], name: "index_grant_periods_on_updated_by_id"
  end

  create_table "grants", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "amount_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.bigint "created_by_id"
    t.text "description"
    t.text "eligibility_criteria"
    t.bigint "funder_id", null: false
    t.string "funder_type", null: false
    t.date "funds_allocation_deadline"
    t.date "funds_received_on"
    t.boolean "in_memoriam", default: false, null: false
    t.string "name", null: false
    t.boolean "planned_giving", default: false, null: false
    t.text "tasks"
    t.datetime "updated_at", null: false
    t.bigint "updated_by_id"
    t.string "funder_display_name"
    t.index ["created_by_id"], name: "index_grants_on_created_by_id"
    t.index ["funder_type", "funder_id"], name: "index_grants_on_funder"
    t.index ["updated_by_id"], name: "index_grants_on_updated_by_id"
  end

  create_table "images", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.string "file_content_type"
    t.string "file_file_name"
    t.integer "file_file_size"
    t.datetime "file_updated_at", precision: nil
    t.integer "owner_id"
    t.string "owner_type"
    t.integer "report_id"
    t.string "type", default: "Images::GalleryImage", null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["owner_id"], name: "index_images_on_owner_id"
    t.index ["type"], name: "index_images_on_type"
  end

  create_table "invoice_line_items", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date"
    t.text "description", null: false
    t.bigint "invoice_id", null: false
    t.integer "quantity", default: 1, null: false
    t.integer "unit_price_cents", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["invoice_id"], name: "index_invoice_line_items_on_invoice_id"
  end

  create_table "invoices", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "attention_person_id"
    t.text "bill_to_additional_info"
    t.bigint "bill_to_address_id"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.date "date", null: false
    t.boolean "hide_address", default: false, null: false
    t.boolean "hide_invoicee", default: false, null: false
    t.bigint "invoicee_id", null: false
    t.string "invoicee_type", null: false
    t.string "number", null: false
    t.integer "total_cents", default: 0, null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["attention_person_id"], name: "index_invoices_on_attention_person_id"
    t.index ["bill_to_address_id"], name: "index_invoices_on_bill_to_address_id"
    t.index ["invoicee_type", "invoicee_id"], name: "index_invoices_on_invoicee"
    t.index ["number"], name: "index_invoices_on_number", unique: true
  end

  create_table "locations", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "city"
    t.string "country"
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.string "state"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_locations_on_created_by_id"
    t.index ["updated_by_id"], name: "index_locations_on_updated_by_id"
  end

  create_table "media_files", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "created_by_id"
    t.string "file_content_type"
    t.string "file_file_name"
    t.integer "file_file_size"
    t.datetime "file_updated_at", precision: nil
    t.integer "report_id"
    t.integer "updated_by_id"
    t.integer "workshop_log_id"
    t.index ["created_by_id"], name: "index_media_files_on_created_by_id"
    t.index ["updated_by_id"], name: "index_media_files_on_updated_by_id"
  end

  create_table "membership_charge_attempts", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "membership_invoice_id", null: false
    t.integer "attempt_number", null: false
    t.string "status", default: "pending", null: false
    t.string "payment_intent_id"
    t.bigint "pay_charge_id"
    t.integer "amount_cents", default: 0, null: false
    t.string "error_code"
    t.text "error_message"
    t.datetime "attempted_at"
    t.date "next_attempt_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["membership_invoice_id", "attempt_number"], name: "index_membership_charge_attempts_on_invoice_and_attempt", unique: true
    t.index ["membership_invoice_id"], name: "index_membership_charge_attempts_on_membership_invoice_id"
    t.index ["pay_charge_id"], name: "index_membership_charge_attempts_on_pay_charge_id"
    t.index ["payment_intent_id"], name: "index_membership_charge_attempts_on_payment_intent_id"
    t.index ["status"], name: "index_membership_charge_attempts_on_status"
  end

  create_table "membership_invoices", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "cost_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.date "end_date", null: false
    t.bigint "membership_id", null: false
    t.date "start_date", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.string "invoicee_type"
    t.bigint "invoicee_id"
    t.bigint "bill_to_address_id"
    t.boolean "hide_invoicee"
    t.boolean "hide_address"
    t.text "bill_to_additional_info"
    t.bigint "attention_person_id"
    t.datetime "payment_in_progress_at"
    t.string "checkout_session_id"
    t.index ["created_by_id"], name: "index_membership_invoices_on_created_by_id"
    t.index ["membership_id"], name: "index_membership_invoices_on_membership_id"
    t.index ["start_date", "end_date"], name: "index_membership_invoices_on_start_date_and_end_date"
    t.index ["updated_by_id"], name: "index_membership_invoices_on_updated_by_id"
  end

  create_table "memberships", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "renewal_off_at"
    t.integer "cost_cents"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.date "end_date", null: false
    t.bigint "person_id", null: false
    t.date "start_date", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.datetime "locked_at"
    t.boolean "autopay_on", default: false, null: false
    t.index ["created_by_id"], name: "index_memberships_on_created_by_id"
    t.index ["person_id"], name: "index_memberships_on_person_id"
    t.index ["updated_by_id"], name: "index_memberships_on_updated_by_id"
  end

  create_table "monthly_reports", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "best_call_time"
    t.boolean "call_requested"
    t.text "comments", size: :long
    t.datetime "created_at", precision: nil, null: false
    t.text "goals", size: :long
    t.text "goals_reached", size: :long
    t.boolean "mail_evaluations"
    t.string "month"
    t.text "most_challenging", size: :long
    t.text "most_effective", size: :long
    t.string "name"
    t.string "num_new_participants"
    t.string "num_ongoing_participants"
    t.integer "organization_id"
    t.integer "organization_user_id"
    t.string "phone"
    t.string "position"
    t.datetime "updated_at", precision: nil, null: false
    t.index ["organization_id"], name: "index_monthly_reports_on_organization_id"
    t.index ["organization_user_id"], name: "index_monthly_reports_on_organization_user_id"
  end

  create_table "notifications", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.boolean "bulk", default: false, null: false
    t.string "channel", default: "autoemail", null: false
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.text "custom_message"
    t.string "custom_subject"
    t.datetime "delivered_at"
    t.string "direction", default: "outgoing", null: false
    t.text "email_body_html", size: :medium
    t.text "email_body_text", size: :medium
    t.text "email_subject", size: :medium
    t.datetime "error_at"
    t.string "error_class"
    t.text "error_message"
    t.boolean "flagged", default: false, null: false
    t.boolean "hide_event_card", default: false, null: false
    t.boolean "hide_ticket_button", default: false, null: false
    t.string "kind", null: false
    t.bigint "linked_callout_id"
    t.integer "linked_resource_id"
    t.integer "noticeable_id"
    t.string "noticeable_type"
    t.integer "notification_type"
    t.integer "parent_notification_id"
    t.bigint "person_id"
    t.string "recipient_email", null: false
    t.string "recipient_role", null: false
    t.boolean "responded", default: false, null: false
    t.integer "root_notification_id"
    t.integer "sender_id"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_notifications_on_created_by_id"
    t.index ["kind"], name: "index_notifications_on_kind"
    t.index ["linked_callout_id"], name: "index_notifications_on_linked_callout_id"
    t.index ["linked_resource_id"], name: "index_notifications_on_linked_resource_id"
    t.index ["noticeable_type", "noticeable_id"], name: "index_notifications_on_noticeable_type_and_noticeable_id"
    t.index ["parent_notification_id"], name: "index_notifications_on_parent_notification_id"
    t.index ["person_id"], name: "index_notifications_on_person_id"
    t.index ["root_notification_id"], name: "index_notifications_on_root_notification_id"
    t.index ["sender_id"], name: "index_notifications_on_sender_id"
    t.index ["updated_by_id"], name: "index_notifications_on_updated_by_id"
  end

  create_table "organization_obligations", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.string "name"
    t.boolean "published", default: false, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_organization_obligations_on_created_by_id"
    t.index ["published"], name: "index_organization_obligations_on_published"
    t.index ["updated_by_id"], name: "index_organization_obligations_on_updated_by_id"
  end

  create_table "organization_statuses", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.string "name"
    t.boolean "published", default: false, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_organization_statuses_on_created_by_id"
    t.index ["published"], name: "index_organization_statuses_on_published"
    t.index ["updated_by_id"], name: "index_organization_statuses_on_updated_by_id"
  end

  create_table "organizations", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.text "description", size: :long
    t.string "email"
    t.date "end_date"
    t.text "filemaker_code"
    t.boolean "high_profile", default: false, null: false
    t.string "internal_id"
    t.boolean "legacy", default: false
    t.integer "legacy_id"
    t.integer "location_id"
    t.text "mission_vision_values"
    t.string "name"
    t.text "notes", size: :long
    t.integer "organization_status_id"
    t.string "organization_type"
    t.string "organization_type_other"
    t.integer "parent_id"
    t.boolean "profile_show_age_ranges", default: true, null: false
    t.boolean "profile_show_description", default: true, null: false
    t.boolean "profile_show_email", default: true, null: false
    t.boolean "profile_show_events_registered", default: true, null: false
    t.boolean "profile_show_phone", default: true, null: false
    t.boolean "profile_show_sectors", default: true, null: false
    t.boolean "profile_show_stories", default: true, null: false
    t.boolean "profile_show_website", default: true, null: false
    t.boolean "profile_show_workshop_logs", default: true, null: false
    t.boolean "profile_show_workshops", default: true, null: false
    t.date "start_date"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.string "website_url"
    t.integer "windows_type_id"
    t.string "tax_id"
    t.boolean "school", default: false, null: false
    t.date "connected_on"
    t.index ["created_by_id"], name: "index_organizations_on_created_by_id"
    t.index ["location_id"], name: "index_organizations_on_location_id"
    t.index ["name"], name: "index_organizations_on_name", unique: true
    t.index ["organization_status_id"], name: "index_organizations_on_organization_status_id"
    t.index ["parent_id"], name: "index_organizations_on_parent_id"
    t.index ["updated_by_id"], name: "index_organizations_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_organizations_on_windows_type_id"
  end

  create_table "other_responses", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.string "field_identifier", null: false
    t.string "kind", null: false
    t.string "normalized_text", null: false
    t.bigint "owner_id", null: false
    t.string "owner_type", null: false
    t.bigint "promotable_id"
    t.string "promotable_type"
    t.bigint "source_form_answer_id"
    t.string "status", default: "pending", null: false
    t.string "text", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_other_responses_on_created_by_id"
    t.index ["owner_type", "owner_id", "field_identifier", "normalized_text"], name: "index_other_responses_on_owner_field_text", unique: true
    t.index ["owner_type", "owner_id"], name: "index_other_responses_on_owner"
    t.index ["promotable_type", "promotable_id"], name: "index_other_responses_on_promotable"
    t.index ["source_form_answer_id"], name: "index_other_responses_on_source_form_answer_id"
    t.index ["updated_by_id"], name: "index_other_responses_on_updated_by_id"
  end

  create_table "passwordless_tokens", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "identifier", null: false
    t.string "token_digest", null: false
    t.datetime "timeout_at", null: false
    t.datetime "claimed_at"
    t.integer "attempts", default: 0, null: false
    t.string "requested_ip"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["identifier"], name: "index_passwordless_tokens_on_identifier", unique: true
    t.index ["token_digest"], name: "index_passwordless_tokens_on_token_digest"
    t.index ["user_id", "timeout_at"], name: "index_passwordless_tokens_on_user_id_and_timeout_at"
    t.index ["user_id"], name: "index_passwordless_tokens_on_user_id"
  end

  create_table "pay_charges", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "amount", null: false
    t.integer "amount_refunded"
    t.integer "application_fee_amount"
    t.datetime "created_at", null: false
    t.string "currency"
    t.bigint "customer_id", null: false
    t.json "data"
    t.json "metadata"
    t.json "object"
    t.string "processor_id", null: false
    t.string "stripe_account"
    t.bigint "subscription_id"
    t.string "type"
    t.datetime "updated_at", null: false
    t.index ["customer_id", "processor_id"], name: "index_pay_charges_on_customer_id_and_processor_id", unique: true
    t.index ["subscription_id"], name: "index_pay_charges_on_subscription_id"
  end

  create_table "pay_customers", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data"
    t.boolean "default"
    t.datetime "deleted_at", precision: nil
    t.json "object"
    t.bigint "owner_id"
    t.string "owner_type"
    t.string "processor", null: false
    t.string "processor_id"
    t.string "stripe_account"
    t.string "type"
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id", "deleted_at"], name: "pay_customer_owner_index", unique: true
    t.index ["processor", "processor_id"], name: "index_pay_customers_on_processor_and_processor_id", unique: true
  end

  create_table "pay_merchants", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "data"
    t.boolean "default"
    t.bigint "owner_id"
    t.string "owner_type"
    t.string "processor", null: false
    t.string "processor_id"
    t.string "type"
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id", "processor"], name: "index_pay_merchants_on_owner_type_and_owner_id_and_processor"
  end

  create_table "pay_payment_methods", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "customer_id", null: false
    t.json "data"
    t.boolean "default"
    t.string "payment_method_type"
    t.string "processor_id", null: false
    t.string "stripe_account"
    t.string "type"
    t.datetime "updated_at", null: false
    t.index ["customer_id", "processor_id"], name: "index_pay_payment_methods_on_customer_id_and_processor_id", unique: true
  end

  create_table "pay_subscriptions", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.decimal "application_fee_percent", precision: 8, scale: 2
    t.datetime "created_at", null: false
    t.datetime "current_period_end", precision: nil
    t.datetime "current_period_start", precision: nil
    t.bigint "customer_id", null: false
    t.json "data"
    t.datetime "ends_at", precision: nil
    t.json "metadata"
    t.boolean "metered"
    t.string "name", null: false
    t.json "object"
    t.string "pause_behavior"
    t.datetime "pause_resumes_at", precision: nil
    t.datetime "pause_starts_at", precision: nil
    t.string "payment_method_id"
    t.string "processor_id", null: false
    t.string "processor_plan", null: false
    t.integer "quantity", default: 1, null: false
    t.string "status", null: false
    t.string "stripe_account"
    t.datetime "trial_ends_at", precision: nil
    t.string "type"
    t.datetime "updated_at", null: false
    t.index ["customer_id", "processor_id"], name: "index_pay_subscriptions_on_customer_id_and_processor_id", unique: true
    t.index ["metered"], name: "index_pay_subscriptions_on_metered"
    t.index ["pause_starts_at"], name: "index_pay_subscriptions_on_pause_starts_at"
  end

  create_table "pay_webhooks", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "event"
    t.string "event_type"
    t.string "processor"
    t.datetime "updated_at", null: false
  end

  create_table "payments", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "amount_cents", null: false
    t.integer "amount_cents_remaining", null: false
    t.string "check_number"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.string "currency", default: "usd", null: false
    t.text "description"
    t.boolean "external_origin", default: true, null: false
    t.string "filemaker_code"
    t.bigint "form_submission_id"
    t.string "memo"
    t.json "metadata"
    t.integer "organization_id"
    t.bigint "pay_charge_id"
    t.string "payer_type", null: false
    t.bigint "person_id"
    t.string "stripe_charge_id"
    t.string "type", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.datetime "reconciliation_acknowledged_at"
    t.index ["created_by_id"], name: "index_payments_on_created_by_id"
    t.index ["filemaker_code"], name: "index_payments_on_filemaker_code"
    t.index ["form_submission_id"], name: "index_payments_on_form_submission_id"
    t.index ["organization_id"], name: "index_payments_on_organization_id"
    t.index ["person_id"], name: "index_payments_on_person_id"
    t.index ["stripe_charge_id"], name: "index_payments_on_stripe_charge_id", unique: true
    t.index ["updated_by_id"], name: "index_payments_on_updated_by_id"
  end

  create_table "people", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.boolean "anonymous_contributions", default: false, null: false
    t.datetime "author_credit_reconciled_at"
    t.string "best_time_to_call"
    t.text "bio"
    t.boolean "blog_contributor", default: false, null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.date "date_of_birth"
    t.string "display_name_preference", null: false
    t.string "email"
    t.string "email_2"
    t.string "email_2_type"
    t.string "email_type"
    t.string "facebook_url"
    t.text "filemaker_code"
    t.string "first_name", null: false
    t.string "instagram_url"
    t.string "last_name", null: false
    t.string "legal_first_name"
    t.string "linked_in_url"
    t.date "member_since"
    t.text "notes"
    t.boolean "profile_is_searchable", default: true, null: false
    t.boolean "profile_show_affiliations", default: true, null: false
    t.boolean "profile_show_age_ranges", default: true, null: false
    t.boolean "profile_show_bio", default: true, null: false
    t.boolean "profile_show_credentials", default: true, null: false
    t.boolean "profile_show_email", default: false, null: false
    t.boolean "profile_show_events_registered", default: true, null: false
    t.boolean "profile_show_member_since", default: true, null: false
    t.boolean "profile_show_monthly_reports", default: true, null: false
    t.boolean "profile_show_phone", default: false, null: false
    t.boolean "profile_show_pronouns", default: false, null: false
    t.boolean "profile_show_resources", default: true, null: false
    t.boolean "profile_show_sectors", default: true, null: false
    t.boolean "profile_show_social_media", default: false, null: false
    t.boolean "profile_show_stories", default: true, null: false
    t.boolean "profile_show_workshop_logs", default: true, null: false
    t.boolean "profile_show_workshop_variations", default: true, null: false
    t.boolean "profile_show_workshops", default: true, null: false
    t.string "pronouns"
    t.string "pronunciation"
    t.string "racial_ethnic_identity"
    t.text "shoutout_text"
    t.string "twitter_url"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.string "youtube_url"
    t.string "middle_name"
    t.index ["created_by_id"], name: "index_people_on_created_by_id"
    t.index ["first_name", "last_name", "email"], name: "index_people_on_name_and_email", unique: true
    t.index ["updated_by_id"], name: "index_people_on_updated_by_id"
  end

  create_table "permissions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "legacy_id"
    t.string "security_cat"
    t.datetime "updated_at", precision: nil, null: false
  end

  create_table "professional_licenses", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "created_by_id"
    t.date "expires_on"
    t.string "issuing_state"
    t.string "kind"
    t.string "number"
    t.bigint "person_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "updated_by_id"
    t.string "issuing_country"
    t.index ["created_by_id"], name: "index_professional_licenses_on_created_by_id"
    t.index ["person_id", "kind", "number"], name: "index_professional_licenses_on_person_kind_number", unique: true
    t.index ["person_id"], name: "index_professional_licenses_on_person_id"
    t.index ["updated_by_id"], name: "index_professional_licenses_on_updated_by_id"
  end

  create_table "profile_change_requests", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "affiliation_id"
    t.datetime "created_at", null: false
    t.text "details"
    t.string "field", null: false
    t.integer "organization_id"
    t.bigint "person_id", null: false
    t.bigint "professional_license_id"
    t.string "proposed_email_type"
    t.date "proposed_end_date"
    t.string "proposed_organization_name"
    t.date "proposed_start_date"
    t.string "proposed_title"
    t.integer "requested_by_id", null: false
    t.string "requested_value"
    t.string "resolution_method"
    t.datetime "reviewed_at"
    t.integer "reviewed_by_id"
    t.text "reviewer_note"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.bigint "proposed_organization_address_id"
    t.string "proposed_street_address"
    t.string "proposed_city"
    t.string "proposed_state"
    t.string "proposed_zip_code"
    t.boolean "leaving_job", default: false, null: false
    t.json "left_organization_ids"
    t.index ["affiliation_id"], name: "index_profile_change_requests_on_affiliation_id"
    t.index ["organization_id"], name: "index_profile_change_requests_on_organization_id"
    t.index ["person_id"], name: "index_profile_change_requests_on_person_id"
    t.index ["professional_license_id"], name: "index_profile_change_requests_on_professional_license_id"
    t.index ["proposed_organization_address_id"], name: "idx_on_proposed_organization_address_id_262f2ec6a0"
    t.index ["requested_by_id"], name: "index_profile_change_requests_on_requested_by_id"
    t.index ["reviewed_by_id"], name: "index_profile_change_requests_on_reviewed_by_id"
    t.index ["status"], name: "index_profile_change_requests_on_status"
  end

  create_table "quotable_item_quotes", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.integer "legacy_id"
    t.integer "quotable_id"
    t.string "quotable_type"
    t.integer "quote_id"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_quotable_item_quotes_on_created_by_id"
    t.index ["quote_id"], name: "index_quotable_item_quotes_on_quote_id"
    t.index ["updated_by_id"], name: "index_quotable_item_quotes_on_updated_by_id"
  end

  create_table "quotes", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "age"
    t.string "author_credit_preference"
    t.bigint "author_id"
    t.text "body", size: :long
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.string "gender", limit: 1
    t.boolean "inactive", default: true
    t.boolean "legacy", default: false
    t.integer "legacy_id"
    t.text "original_body", size: :long
    t.boolean "published", default: false, null: false
    t.string "speaker_name"
    t.boolean "standout", default: false, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.integer "workshop_id"
    t.index ["author_id"], name: "index_quotes_on_author_id"
    t.index ["created_by_id"], name: "index_quotes_on_created_by_id"
    t.index ["published"], name: "index_quotes_on_published"
    t.index ["standout"], name: "index_quotes_on_standout"
    t.index ["updated_by_id"], name: "index_quotes_on_updated_by_id"
    t.index ["workshop_id"], name: "index_quotes_on_workshop_id"
  end

  create_table "refunds", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "amount_cents", null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.string "method", null: false
    t.bigint "recipient_id", null: false
    t.string "recipient_type", null: false
    t.bigint "refundable_id", null: false
    t.string "refundable_type", null: false
    t.string "stripe_refund_id"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_refunds_on_created_by_id"
    t.index ["recipient_type", "recipient_id"], name: "index_refunds_on_recipient"
    t.index ["refundable_type", "refundable_id"], name: "index_refunds_on_refundable"
    t.index ["stripe_refund_id"], name: "index_refunds_on_stripe_refund_id", unique: true
    t.index ["updated_by_id"], name: "index_refunds_on_updated_by_id"
  end

  create_table "registration_ticket_callout_forms", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.datetime "display_from"
    t.integer "form_id", null: false
    t.integer "position", null: false
    t.bigint "registration_ticket_callout_id", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_registration_ticket_callout_forms_on_created_by_id"
    t.index ["form_id"], name: "index_registration_ticket_callout_forms_on_form_id"
    t.index ["registration_ticket_callout_id"], name: "idx_on_registration_ticket_callout_id_0816b1b86c"
    t.index ["updated_by_id"], name: "index_registration_ticket_callout_forms_on_updated_by_id"
  end

  create_table "registration_ticket_callout_resources", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.text "page_content"
    t.integer "position", null: false
    t.bigint "registration_ticket_callout_id", null: false
    t.integer "resource_id", null: false
    t.string "subtitle"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_registration_ticket_callout_resources_on_created_by_id"
    t.index ["registration_ticket_callout_id", "resource_id"], name: "index_callout_resources_on_callout_and_resource", unique: true
    t.index ["registration_ticket_callout_id"], name: "index_callout_resources_on_callout_id"
    t.index ["resource_id"], name: "index_callout_resources_on_resource_id"
    t.index ["updated_by_id"], name: "index_registration_ticket_callout_resources_on_updated_by_id"
  end

  create_table "registration_ticket_callouts", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "builtin_key"
    t.string "callout_type", default: "reference", null: false
    t.boolean "ce_payment_access_gated", default: false, null: false
    t.string "color_class"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.text "description"
    t.datetime "display_from"
    t.bigint "event_id", null: false
    t.boolean "hidden", default: false, null: false
    t.string "icon_class"
    t.boolean "payment_access_gated", default: false, null: false
    t.integer "position", null: false
    t.string "subtitle"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.boolean "attended_gated", default: false, null: false
    t.index ["created_by_id"], name: "index_registration_ticket_callouts_on_created_by_id"
    t.index ["event_id", "builtin_key"], name: "index_registration_ticket_callouts_on_event_id_and_builtin_key", unique: true
    t.index ["event_id", "position"], name: "index_registration_ticket_callouts_on_event_id_and_position"
    t.index ["event_id"], name: "index_registration_ticket_callouts_on_event_id"
    t.index ["updated_by_id"], name: "index_registration_ticket_callouts_on_updated_by_id"
  end

  create_table "report_form_field_answers", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "answer", size: :long
    t.integer "answer_option_id"
    t.datetime "created_at", precision: nil
    t.integer "created_by_id"
    t.integer "form_field_id"
    t.integer "report_id"
    t.datetime "updated_at", precision: nil
    t.integer "updated_by_id"
    t.integer "workshop_log_id"
    t.index ["answer_option_id"], name: "index_report_form_field_answers_on_answer_option_id"
    t.index ["created_by_id"], name: "index_report_form_field_answers_on_created_by_id"
    t.index ["form_field_id"], name: "index_report_form_field_answers_on_form_field_id"
    t.index ["report_id"], name: "index_report_form_field_answers_on_report_id"
    t.index ["updated_by_id"], name: "index_report_form_field_answers_on_updated_by_id"
    t.index ["workshop_log_id"], name: "index_report_form_field_answers_on_workshop_log_id"
  end

  create_table "reports", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "adults_first_time", default: 0
    t.integer "adults_ongoing", default: 0
    t.string "author_credit_preference"
    t.bigint "author_id"
    t.integer "children_first_time", default: 0
    t.integer "children_ongoing", default: 0
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.date "date"
    t.string "external_workshop_title"
    t.string "form_file_content_type"
    t.string "form_file_file_name"
    t.integer "form_file_file_size"
    t.datetime "form_file_updated_at", precision: nil
    t.boolean "has_attachment", default: false
    t.integer "organization_id"
    t.string "other_description"
    t.integer "owner_id"
    t.string "owner_type"
    t.integer "rating", default: 0
    t.integer "teens_first_time", default: 0
    t.integer "teens_ongoing", default: 0
    t.string "type"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.integer "windows_type_id"
    t.integer "workshop_id"
    t.string "workshop_name"
    t.index ["author_id"], name: "index_reports_on_author_id"
    t.index ["created_by_id"], name: "index_reports_on_created_by_id"
    t.index ["organization_id"], name: "index_reports_on_organization_id"
    t.index ["type", "date"], name: "index_reports_on_type_and_date"
    t.index ["type", "organization_id"], name: "index_reports_on_type_and_organization_id"
    t.index ["updated_by_id"], name: "index_reports_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_reports_on_windows_type_id"
    t.index ["workshop_id"], name: "index_reports_on_workshop_id"
  end

  create_table "resources", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "agency"
    t.string "author_credit_preference"
    t.bigint "author_id"
    t.text "body", size: :long
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.boolean "featured", default: false
    t.boolean "female", default: false
    t.string "filemaker_code"
    t.boolean "hidden_from_search", default: false, null: false
    t.boolean "inactive", default: true
    t.string "kind"
    t.boolean "legacy"
    t.string "legacy_author_name"
    t.integer "legacy_id"
    t.boolean "male", default: false
    t.integer "organization_id"
    t.integer "position"
    t.boolean "publicly_featured", default: false, null: false
    t.boolean "publicly_visible", default: false, null: false
    t.boolean "published", default: false, null: false
    t.string "title"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.string "url"
    t.integer "windows_type_id"
    t.string "role"
    t.index ["author_id"], name: "index_resources_on_author_id"
    t.index ["created_by_id"], name: "index_resources_on_created_by_id"
    t.index ["organization_id"], name: "index_resources_on_organization_id"
    t.index ["published"], name: "index_resources_on_published"
    t.index ["role"], name: "index_resources_on_role", unique: true
    t.index ["updated_by_id"], name: "index_resources_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_resources_on_windows_type_id"
  end

  create_table "roles", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "role", null: false
    t.string "roleable_type"
    t.bigint "roleable_id"
    t.integer "created_by_id"
    t.integer "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "granted_at"
    t.datetime "ended_at"
    t.string "ended_reason"
    t.integer "ended_by_id"
    t.index ["created_by_id"], name: "index_roles_on_created_by_id"
    t.index ["ended_by_id"], name: "index_roles_on_ended_by_id"
    t.index ["roleable_type", "roleable_id"], name: "index_roles_on_roleable"
    t.index ["updated_by_id"], name: "index_roles_on_updated_by_id"
    t.index ["user_id", "role", "roleable_type", "roleable_id"], name: "index_roles_on_user_role_and_roleable", unique: true
    t.index ["user_id"], name: "index_roles_on_user_id"
  end

  create_table "scholarship_agreement_responses", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "amount_cents"
    t.integer "contribution_cents"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.text "reason"
    t.datetime "responded_at", null: false
    t.integer "responded_by_id"
    t.string "responder"
    t.bigint "scholarship_id", null: false
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_scholarship_agreement_responses_on_created_by_id"
    t.index ["responded_by_id"], name: "index_scholarship_agreement_responses_on_responded_by_id"
    t.index ["scholarship_id"], name: "index_scholarship_agreement_responses_on_scholarship_id"
    t.index ["updated_by_id"], name: "index_scholarship_agreement_responses_on_updated_by_id"
  end

  create_table "scholarships", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "agreement_response_status", default: "pending", null: false
    t.integer "amount_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.bigint "grant_id"
    t.bigint "recipient_id", null: false
    t.boolean "tasks_completed", default: false, null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.bigint "grant_period_id"
    t.index ["created_by_id"], name: "index_scholarships_on_created_by_id"
    t.index ["grant_id"], name: "index_scholarships_on_grant_id"
    t.index ["grant_period_id"], name: "index_scholarships_on_grant_period_id"
    t.index ["recipient_id"], name: "index_scholarships_on_recipient_id"
    t.index ["updated_by_id"], name: "index_scholarships_on_updated_by_id"
  end

  create_table "sectorable_items", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.boolean "is_leader", default: false, null: false
    t.boolean "is_primary", default: false, null: false
    t.integer "sector_id"
    t.integer "sectorable_id"
    t.string "sectorable_type"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_sectorable_items_on_created_by_id"
    t.index ["sector_id", "sectorable_type", "sectorable_id"], name: "index_sectorable_items_uniqueness", unique: true
    t.index ["sector_id"], name: "index_sectorable_items_on_sector_id"
    t.index ["sectorable_type", "sectorable_id"], name: "index_sectorable_items_on_sectorable_type_and_sectorable_id"
    t.index ["updated_by_id"], name: "index_sectorable_items_on_updated_by_id"
  end

  create_table "sectors", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.text "description"
    t.string "name"
    t.boolean "published", default: false
    t.integer "story_share_position"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.boolean "story_share_home_section", default: true, null: false
    t.index ["created_by_id"], name: "index_sectors_on_created_by_id"
    t.index ["story_share_position"], name: "index_sectors_on_story_share_position"
    t.index ["updated_by_id"], name: "index_sectors_on_updated_by_id"
  end

  create_table "settings", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.boolean "singleton", default: true, null: false
    t.integer "organization_id"
    t.string "info_email"
    t.string "reply_to_email"
    t.string "programs_email"
    t.string "no_reply_email"
    t.string "invoice_prefix"
    t.integer "annual_membership_cents"
    t.integer "membership_renewal_window_days"
    t.integer "created_by_id"
    t.integer "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "return_address_id"
    t.bigint "remittance_address_id"
    t.string "contact_attention"
    t.bigint "ce_administrator_id"
    t.string "ce_provider_number"
    t.string "ce_administrator_title"
    t.string "ce_accreditation_body"
    t.string "ce_accreditation_url"
    t.string "ce_accreditation_abbreviation"
    t.integer "import_user_id"
    t.integer "home_featured_stories_limit"
    t.bigint "participant_credit_person_id"
    t.integer "membership_autopay_window_days"
    t.bigint "story_share_hero_story_id"
    t.bigint "external_payer_person_id"
    t.bigint "programs_person_id"
    t.bigint "trainings_person_id"
    t.bigint "facilitator_person_id"
    t.bigint "staff_person_id"
    t.bigint "info_email_person_id"
    t.bigint "no_reply_email_person_id"
    t.bigint "reply_to_email_person_id"
    t.string "trainings_email"
    t.index ["ce_administrator_id"], name: "index_settings_on_ce_administrator_id"
    t.index ["created_by_id"], name: "index_settings_on_created_by_id"
    t.index ["external_payer_person_id"], name: "index_settings_on_external_payer_person_id"
    t.index ["facilitator_person_id"], name: "index_settings_on_facilitator_person_id"
    t.index ["import_user_id"], name: "index_settings_on_import_user_id"
    t.index ["info_email_person_id"], name: "index_settings_on_info_email_person_id"
    t.index ["no_reply_email_person_id"], name: "index_settings_on_no_reply_email_person_id"
    t.index ["organization_id"], name: "index_settings_on_organization_id"
    t.index ["participant_credit_person_id"], name: "index_settings_on_participant_credit_person_id"
    t.index ["programs_person_id"], name: "index_settings_on_programs_person_id"
    t.index ["remittance_address_id"], name: "index_settings_on_remittance_address_id"
    t.index ["reply_to_email_person_id"], name: "index_settings_on_reply_to_email_person_id"
    t.index ["return_address_id"], name: "index_settings_on_return_address_id"
    t.index ["singleton"], name: "index_settings_on_singleton", unique: true
    t.index ["staff_person_id"], name: "index_settings_on_staff_person_id"
    t.index ["story_share_hero_story_id"], name: "index_settings_on_story_share_hero_story_id"
    t.index ["trainings_person_id"], name: "index_settings_on_trainings_person_id"
    t.index ["updated_by_id"], name: "index_settings_on_updated_by_id"
  end

  create_table "staff_aliases", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.boolean "ignored", default: false, null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.integer "user_id"
    t.index ["name"], name: "index_staff_aliases_on_name", unique: true
    t.index ["user_id"], name: "index_staff_aliases_on_user_id"
  end

  create_table "staff_taggings", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "created_by_id"
    t.boolean "marked", default: false, null: false
    t.bigint "staff_tag_id", null: false
    t.bigint "staff_taggable_id", null: false
    t.string "staff_taggable_type", null: false
    t.datetime "updated_at", null: false
    t.bigint "updated_by_id"
    t.index ["created_by_id"], name: "index_staff_taggings_on_created_by_id"
    t.index ["marked"], name: "index_staff_taggings_on_marked"
    t.index ["staff_tag_id", "staff_taggable_type", "staff_taggable_id"], name: "index_staff_taggings_uniqueness", unique: true
    t.index ["staff_tag_id"], name: "index_staff_taggings_on_staff_tag_id"
    t.index ["staff_taggable_type", "staff_taggable_id"], name: "index_staff_taggings_on_staff_taggable"
    t.index ["updated_by_id"], name: "index_staff_taggings_on_updated_by_id"
  end

  create_table "staff_tags", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "created_by_id"
    t.text "description"
    t.string "mark_label"
    t.string "name", null: false
    t.boolean "published", default: true, null: false
    t.datetime "updated_at", null: false
    t.bigint "updated_by_id"
    t.index ["created_by_id"], name: "index_staff_tags_on_created_by_id"
    t.index ["name"], name: "index_staff_tags_on_name", unique: true
    t.index ["published"], name: "index_staff_tags_on_published"
    t.index ["updated_by_id"], name: "index_staff_tags_on_updated_by_id"
  end

  create_table "stories", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "author_credit_preference"
    t.bigint "author_id"
    t.text "body"
    t.datetime "created_at", null: false
    t.integer "created_by_id", null: false
    t.boolean "featured", default: false, null: false
    t.integer "organization_id"
    t.boolean "permission_given"
    t.boolean "publicly_featured", default: false, null: false
    t.boolean "publicly_visible", default: false, null: false
    t.boolean "published", default: false, null: false
    t.bigint "spotlighted_facilitator_id"
    t.bigint "story_idea_id"
    t.string "title"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id", null: false
    t.string "website_url"
    t.integer "windows_type_id", null: false
    t.string "youtube_url"
    t.bigint "co_author_id"
    t.string "co_author_credit_preference"
    t.integer "story_share_carousel_position"
    t.boolean "funder_only", default: false, null: false
    t.index ["author_id"], name: "index_stories_on_author_id"
    t.index ["co_author_id"], name: "index_stories_on_co_author_id"
    t.index ["created_by_id"], name: "index_stories_on_created_by_id"
    t.index ["organization_id"], name: "index_stories_on_organization_id"
    t.index ["published"], name: "index_stories_on_published"
    t.index ["spotlighted_facilitator_id"], name: "index_stories_on_spotlighted_facilitator_id"
    t.index ["story_idea_id"], name: "index_stories_on_story_idea_id"
    t.index ["story_share_carousel_position"], name: "index_stories_on_story_share_carousel_position"
    t.index ["updated_by_id"], name: "index_stories_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_stories_on_windows_type_id"
  end

  create_table "stories_workshops", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "story_id", null: false
    t.integer "workshop_id"
    t.string "external_workshop_title"
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["story_id", "position"], name: "index_stories_workshops_on_story_id_and_position"
    t.index ["story_id", "workshop_id", "external_workshop_title"], name: "index_stories_workshops_on_story_workshop_and_title", unique: true
    t.index ["story_id"], name: "index_stories_workshops_on_story_id"
    t.index ["workshop_id"], name: "index_stories_workshops_on_workshop_id"
  end

  create_table "story_ideas", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "author_credit_preference"
    t.bigint "author_id"
    t.text "body"
    t.datetime "created_at", null: false
    t.integer "created_by_id", null: false
    t.integer "organization_id"
    t.boolean "permission_given"
    t.string "title"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id", null: false
    t.integer "windows_type_id", null: false
    t.string "youtube_url"
    t.bigint "co_author_id"
    t.string "co_author_credit_preference"
    t.bigint "spotlighted_facilitator_id"
    t.boolean "funder_only", default: false, null: false
    t.index ["author_id"], name: "index_story_ideas_on_author_id"
    t.index ["co_author_id"], name: "index_story_ideas_on_co_author_id"
    t.index ["created_by_id"], name: "index_story_ideas_on_created_by_id"
    t.index ["organization_id"], name: "index_story_ideas_on_organization_id"
    t.index ["spotlighted_facilitator_id"], name: "index_story_ideas_on_spotlighted_facilitator_id"
    t.index ["updated_by_id"], name: "index_story_ideas_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_story_ideas_on_windows_type_id"
  end

  create_table "story_ideas_workshops", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "story_idea_id", null: false
    t.integer "workshop_id"
    t.string "external_workshop_title"
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["story_idea_id", "position"], name: "index_story_ideas_workshops_on_story_idea_id_and_position"
    t.index ["story_idea_id", "workshop_id", "external_workshop_title"], name: "index_story_ideas_workshops_on_idea_workshop_and_title", unique: true
    t.index ["story_idea_id"], name: "index_story_ideas_workshops_on_story_idea_id"
    t.index ["workshop_id"], name: "index_story_ideas_workshops_on_workshop_id"
  end

  create_table "tag_aliases", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "aliasable_id"
    t.string "aliasable_type"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.boolean "ignored", default: false, null: false
    t.string "name", null: false
    t.boolean "proposed", default: false, null: false
    t.string "source", null: false
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.index ["aliasable_type", "aliasable_id"], name: "index_tag_aliases_on_aliasable"
    t.index ["name", "aliasable_type", "aliasable_id"], name: "index_tag_aliases_on_name_and_aliasable", unique: true
  end

  create_table "topic_subscription_types", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.bigint "created_by_id"
    t.text "description"
    t.boolean "event_selector", default: false, null: false
    t.string "key", null: false
    t.string "mark_label"
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.bigint "updated_by_id"
    t.index ["archived_at"], name: "index_topic_subscription_types_on_archived_at"
    t.index ["key"], name: "index_topic_subscription_types_on_key", unique: true
    t.index ["name"], name: "index_topic_subscription_types_on_name", unique: true
  end

  create_table "topic_subscriptions", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "created_by_id"
    t.bigint "interested_event_id"
    t.boolean "marked", default: false, null: false
    t.integer "organization_id"
    t.bigint "person_id", null: false
    t.string "source"
    t.datetime "subscribed_at", null: false
    t.bigint "topic_subscription_type_id", null: false
    t.datetime "unsubscribed_at"
    t.datetime "updated_at", null: false
    t.bigint "updated_by_id"
    t.index ["created_by_id"], name: "index_topic_subscriptions_on_created_by_id"
    t.index ["interested_event_id"], name: "index_topic_subscriptions_on_interested_event_id"
    t.index ["marked"], name: "index_topic_subscriptions_on_marked"
    t.index ["organization_id"], name: "index_topic_subscriptions_on_organization_id"
    t.index ["person_id"], name: "index_topic_subscriptions_on_person_id"
    t.index ["topic_subscription_type_id"], name: "index_topic_subscriptions_on_topic_subscription_type_id"
    t.index ["unsubscribed_at"], name: "index_topic_subscriptions_on_unsubscribed_at"
    t.index ["updated_by_id"], name: "index_topic_subscriptions_on_updated_by_id"
  end

  create_table "user_form_form_fields", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.integer "form_field_id"
    t.text "text", size: :long
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.integer "user_form_id"
    t.index ["created_by_id"], name: "index_user_form_form_fields_on_created_by_id"
    t.index ["form_field_id"], name: "index_user_form_form_fields_on_form_field_id"
    t.index ["updated_by_id"], name: "index_user_form_form_fields_on_updated_by_id"
    t.index ["user_form_id"], name: "index_user_form_form_fields_on_user_form_id"
  end

  create_table "user_forms", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.integer "form_id"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.integer "user_id"
    t.index ["created_by_id"], name: "index_user_forms_on_created_by_id"
    t.index ["form_id"], name: "index_user_forms_on_form_id"
    t.index ["updated_by_id"], name: "index_user_forms_on_updated_by_id"
    t.index ["user_id"], name: "index_user_forms_on_user_id"
  end

  create_table "user_permissions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "permission_id"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "user_id"
    t.index ["permission_id"], name: "index_user_permissions_on_permission_id"
    t.index ["user_id"], name: "index_user_permissions_on_user_id"
  end

  create_table "users", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "address"
    t.string "address2"
    t.string "avatar_content_type"
    t.string "avatar_file_name"
    t.integer "avatar_file_size"
    t.datetime "avatar_updated_at", precision: nil
    t.string "best_time_to_call"
    t.date "birthday"
    t.string "city"
    t.string "city2"
    t.text "comment", size: :long
    t.datetime "confirmation_sent_at"
    t.string "confirmation_token"
    t.datetime "confirmed_at"
    t.datetime "created_at", precision: nil
    t.integer "created_by_id"
    t.datetime "current_sign_in_at", precision: nil
    t.string "current_sign_in_ip"
    t.string "email", default: "", null: false
    t.string "email_type"
    t.string "encrypted_password", default: "", null: false
    t.integer "failed_attempts", default: 0, null: false
    t.bigint "favorite_event_id"
    t.string "first_name", default: ""
    t.boolean "inactive", default: false
    t.string "last_name", default: ""
    t.datetime "last_sign_in_at", precision: nil
    t.string "last_sign_in_ip"
    t.boolean "legacy", default: false
    t.integer "legacy_id"
    t.datetime "locked_at"
    t.text "notes", size: :long
    t.bigint "person_id"
    t.string "phone"
    t.string "phone2"
    t.string "phone3"
    t.integer "primary_address"
    t.datetime "remember_created_at", precision: nil
    t.datetime "reset_password_sent_at", precision: nil
    t.string "reset_password_token"
    t.integer "sign_in_count", default: 0, null: false
    t.string "state"
    t.string "state2"
    t.string "subscribecode"
    t.boolean "super_user", default: false, null: false
    t.string "time_zone", default: "Pacific Time (US & Canada)"
    t.string "unconfirmed_email"
    t.string "unlock_token"
    t.datetime "updated_at", precision: nil
    t.integer "updated_by_id"
    t.datetime "welcome_instructions_created_at"
    t.datetime "welcome_instructions_sent_at"
    t.integer "welcome_instructions_sent_by_id"
    t.string "welcome_instructions_token"
    t.string "zip"
    t.string "zip2"
    t.index ["confirmation_token"], name: "index_users_on_confirmation_token", unique: true
    t.index ["created_by_id"], name: "index_users_on_created_by_id"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["favorite_event_id"], name: "index_users_on_favorite_event_id"
    t.index ["person_id"], name: "index_users_on_person_id"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["unlock_token"], name: "index_users_on_unlock_token", unique: true
    t.index ["updated_by_id"], name: "index_users_on_updated_by_id"
    t.index ["welcome_instructions_sent_by_id"], name: "index_users_on_welcome_instructions_sent_by_id"
    t.index ["welcome_instructions_token"], name: "index_users_on_welcome_instructions_token", unique: true
  end

  create_table "versions", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at"
    t.string "event", null: false
    t.bigint "item_id", null: false
    t.string "item_type", null: false
    t.text "object", size: :long
    t.text "object_changes", size: :long
    t.string "whodunnit"
    t.index ["item_type", "item_id"], name: "index_versions_on_item_type_and_item_id"
  end

  create_table "video_recordings", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.boolean "featured", default: false, null: false
    t.boolean "is_instructional", default: true, null: false
    t.boolean "is_podcast", default: false, null: false
    t.integer "position", default: 10, null: false
    t.boolean "publicly_featured", default: false, null: false
    t.boolean "publicly_visible", default: false, null: false
    t.boolean "published", default: false, null: false
    t.string "title"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.string "youtube_url"
    t.bigint "author_id"
    t.string "author_credit_preference"
    t.index ["author_id"], name: "index_video_recordings_on_author_id"
    t.index ["created_by_id"], name: "index_video_recordings_on_created_by_id"
    t.index ["featured"], name: "index_video_recordings_on_featured"
    t.index ["is_instructional"], name: "index_video_recordings_on_is_instructional"
    t.index ["is_podcast"], name: "index_video_recordings_on_is_podcast"
    t.index ["published"], name: "index_video_recordings_on_published"
    t.index ["title"], name: "index_video_recordings_on_title"
    t.index ["updated_by_id"], name: "index_video_recordings_on_updated_by_id"
  end

  create_table "windows_types", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.integer "legacy_id"
    t.string "name"
    t.string "short_name"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.index ["created_by_id"], name: "index_windows_types_on_created_by_id"
    t.index ["updated_by_id"], name: "index_windows_types_on_updated_by_id"
  end

  create_table "workshop_age_ranges", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "age_range_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "workshop_id"
    t.index ["age_range_id"], name: "index_workshop_age_ranges_on_age_range_id"
    t.index ["workshop_id"], name: "index_workshop_age_ranges_on_workshop_id"
  end

  create_table "workshop_ideas", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "age_range"
    t.text "age_range_spanish"
    t.string "author_credit_preference"
    t.bigint "author_id"
    t.text "closing"
    t.text "closing_spanish"
    t.datetime "created_at", null: false
    t.integer "created_by_id", null: false
    t.text "creation"
    t.text "creation_spanish"
    t.text "demonstration"
    t.text "demonstration_spanish"
    t.text "description"
    t.text "description_spanish"
    t.text "instructions"
    t.text "instructions_spanish"
    t.text "introduction"
    t.text "introduction_spanish"
    t.text "materials"
    t.text "materials_spanish"
    t.text "misc_instructions_spanish"
    t.text "notes"
    t.text "notes_spanish"
    t.text "objective"
    t.text "objective_spanish"
    t.text "opening_circle"
    t.text "opening_circle_spanish"
    t.text "optional_materials"
    t.text "optional_materials_spanish"
    t.text "setup"
    t.text "setup_spanish"
    t.text "staff_notes"
    t.integer "time_closing"
    t.integer "time_creation"
    t.integer "time_demonstration"
    t.integer "time_hours"
    t.integer "time_intro"
    t.integer "time_minutes"
    t.integer "time_opening"
    t.integer "time_opening_circle"
    t.integer "time_warm_up"
    t.text "timeframe"
    t.text "timeframe_spanish"
    t.text "tips"
    t.text "tips_spanish"
    t.string "title"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id", null: false
    t.text "visualization"
    t.text "visualization_spanish"
    t.text "warm_up"
    t.text "warm_up_spanish"
    t.integer "windows_type_id", null: false
    t.integer "organization_id"
    t.index ["author_id"], name: "index_workshop_ideas_on_author_id"
    t.index ["created_by_id"], name: "index_workshop_ideas_on_created_by_id"
    t.index ["organization_id"], name: "index_workshop_ideas_on_organization_id"
    t.index ["updated_by_id"], name: "index_workshop_ideas_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_workshop_ideas_on_windows_type_id"
  end

  create_table "workshop_logs", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "adults_first_time", default: 0
    t.integer "adults_ongoing", default: 0
    t.string "author_credit_preference"
    t.bigint "author_id"
    t.integer "children_first_time", default: 0
    t.integer "children_ongoing", default: 0
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.string "external_workshop_title"
    t.integer "organization_id"
    t.integer "rating", default: 0
    t.integer "teens_first_time", default: 0
    t.integer "teens_ongoing", default: 0
    t.integer "total_adults", default: 0
    t.integer "total_children", default: 0
    t.integer "total_teens", default: 0
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.integer "windows_type_id"
    t.date "workshop_held_on"
    t.integer "workshop_id"
    t.index ["author_id"], name: "index_workshop_logs_on_author_id"
    t.index ["created_by_id"], name: "index_workshop_logs_on_created_by_id"
    t.index ["organization_id", "workshop_held_on"], name: "index_workshop_logs_on_org_and_workshop_held_on"
    t.index ["organization_id"], name: "index_workshop_logs_on_organization_id"
    t.index ["updated_by_id"], name: "index_workshop_logs_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_workshop_logs_on_windows_type_id"
    t.index ["workshop_held_on"], name: "index_workshop_logs_on_workshop_held_on"
    t.index ["workshop_id"], name: "index_workshop_logs_on_workshop_id"
  end

  create_table "workshop_series_memberships", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.integer "position", default: 1, null: false
    t.string "series_description"
    t.string "series_description_spanish"
    t.string "theme_name"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.integer "workshop_child_id", null: false
    t.integer "workshop_parent_id", null: false
    t.index ["created_by_id"], name: "index_workshop_series_memberships_on_created_by_id"
    t.index ["updated_by_id"], name: "index_workshop_series_memberships_on_updated_by_id"
    t.index ["workshop_child_id"], name: "fk_rails_c3357d1053"
    t.index ["workshop_parent_id", "workshop_child_id"], name: "index_workshop_series_memberships_on_parent_and_child", unique: true
  end

  create_table "workshop_variation_ideas", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "author_credit_preference"
    t.bigint "author_id"
    t.text "body", size: :long
    t.datetime "created_at", null: false
    t.integer "created_by_id", null: false
    t.string "name", null: false
    t.integer "organization_id", null: false
    t.boolean "permission_given"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id", null: false
    t.integer "windows_type_id", null: false
    t.integer "workshop_id", null: false
    t.string "youtube_url"
    t.index ["author_id"], name: "index_workshop_variation_ideas_on_author_id"
    t.index ["body"], name: "index_workshop_variation_ideas_on_body", type: :fulltext
    t.index ["created_by_id"], name: "index_workshop_variation_ideas_on_created_by_id"
    t.index ["name"], name: "index_workshop_variation_ideas_on_name"
    t.index ["organization_id"], name: "index_workshop_variation_ideas_on_organization_id"
    t.index ["updated_by_id"], name: "index_workshop_variation_ideas_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_workshop_variation_ideas_on_windows_type_id"
    t.index ["workshop_id"], name: "index_workshop_variation_ideas_on_workshop_id"
  end

  create_table "workshop_variations", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "author_credit_preference"
    t.bigint "author_id"
    t.text "body", size: :long
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.boolean "inactive", default: true
    t.boolean "legacy", default: false
    t.string "name"
    t.integer "organization_id"
    t.integer "position"
    t.boolean "publicly_visible", default: false, null: false
    t.boolean "published", default: false, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.integer "windows_type_id"
    t.integer "workshop_id"
    t.bigint "workshop_variation_idea_id"
    t.string "youtube_url"
    t.index ["author_id"], name: "index_workshop_variations_on_author_id"
    t.index ["created_by_id"], name: "index_workshop_variations_on_created_by_id"
    t.index ["organization_id"], name: "index_workshop_variations_on_organization_id"
    t.index ["published"], name: "index_workshop_variations_on_published"
    t.index ["updated_by_id"], name: "index_workshop_variations_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_workshop_variations_on_windows_type_id"
    t.index ["workshop_id"], name: "index_workshop_variations_on_workshop_id"
    t.index ["workshop_variation_idea_id"], name: "index_workshop_variations_on_workshop_variation_idea_id"
  end

  create_table "workshops", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "age_range", size: :long
    t.text "age_range_spanish", size: :long
    t.string "author_credit_preference"
    t.bigint "author_id"
    t.string "author_location"
    t.text "closing", size: :long
    t.text "closing_spanish", size: :long
    t.datetime "created_at", precision: nil, null: false
    t.integer "created_by_id"
    t.text "creation", size: :long
    t.text "creation_spanish", size: :long
    t.text "demonstration", size: :long
    t.text "demonstration_spanish", size: :long
    t.text "description", size: :long
    t.text "description_spanish", size: :long
    t.text "extra_field", size: :medium
    t.text "extra_field_spanish", size: :medium
    t.boolean "featured", default: false
    t.string "filemaker_code"
    t.string "full_name"
    t.string "header_content_type"
    t.string "header_file_name"
    t.integer "header_file_size"
    t.datetime "header_updated_at", precision: nil
    t.boolean "inactive", default: true
    t.text "instructions", size: :long
    t.text "instructions_spanish", size: :long
    t.text "introduction", size: :long
    t.text "introduction_spanish", size: :long
    t.integer "led_count", default: 0
    t.boolean "legacy", default: false
    t.integer "legacy_id"
    t.text "materials", size: :long
    t.text "materials_spanish", size: :long
    t.string "misc1"
    t.text "misc1_spanish", size: :long
    t.string "misc2"
    t.text "misc2_spanish", size: :long
    t.text "misc_instructions", size: :long
    t.text "misc_instructions_spanish", size: :long
    t.integer "month"
    t.text "notes", size: :long
    t.text "notes_spanish", size: :long
    t.text "objective", size: :long
    t.text "objective_spanish", size: :long
    t.text "opening_circle", size: :long
    t.text "opening_circle_spanish", size: :long
    t.text "optional_materials", size: :long
    t.text "optional_materials_spanish", size: :long
    t.string "photo_caption"
    t.string "pub_issue"
    t.boolean "publicly_featured", default: false, null: false
    t.boolean "publicly_visible", default: false, null: false
    t.boolean "published", default: false, null: false
    t.boolean "searchable", default: false
    t.text "setup", size: :long
    t.text "setup_spanish", size: :long
    t.string "thumbnail_content_type"
    t.string "thumbnail_file_name"
    t.integer "thumbnail_file_size"
    t.datetime "thumbnail_updated_at", precision: nil
    t.integer "time_closing"
    t.integer "time_creation"
    t.integer "time_demonstration"
    t.integer "time_intro"
    t.integer "time_opening"
    t.integer "time_opening_circle"
    t.integer "time_warm_up"
    t.text "timeframe", size: :long
    t.text "timeframe_spanish", size: :long
    t.text "timestamps", size: :long
    t.text "tips", size: :long
    t.text "tips_spanish", size: :long
    t.string "title"
    t.datetime "updated_at", precision: nil, null: false
    t.integer "updated_by_id"
    t.text "visualization", size: :long
    t.text "visualization_spanish", size: :long
    t.text "warm_up", size: :long
    t.text "warm_up_spanish", size: :long
    t.integer "windows_type_id"
    t.bigint "workshop_idea_id"
    t.integer "year"
    t.integer "organization_id"
    t.index ["author_id"], name: "index_workshops_on_author_id"
    t.index ["created_at"], name: "index_workshops_on_created_at"
    t.index ["created_by_id"], name: "index_workshops_on_created_by_id"
    t.index ["inactive", "led_count", "title"], name: "index_workshops_on_inactive_and_led_count_and_title"
    t.index ["led_count"], name: "index_workshops_on_led_count"
    t.index ["organization_id"], name: "index_workshops_on_organization_id"
    t.index ["published"], name: "index_workshops_on_published"
    t.index ["title", "full_name", "objective", "materials", "introduction", "demonstration", "opening_circle", "warm_up", "creation", "closing", "notes", "tips", "misc1", "misc2"], name: "workshop_fullsearch", type: :fulltext
    t.index ["title"], name: "index_workshops_on_title", type: :fulltext
    t.index ["title"], name: "workshop_fullsearch_title", type: :fulltext
    t.index ["updated_by_id"], name: "index_workshops_on_updated_by_id"
    t.index ["windows_type_id"], name: "index_workshops_on_windows_type_id"
    t.index ["workshop_idea_id"], name: "index_workshops_on_workshop_idea_id"
    t.index ["year", "month"], name: "index_workshops_on_year_and_month"
  end

  add_foreign_key "action_text_mentions", "action_text_rich_texts"
  add_foreign_key "action_text_mentions", "users", column: "created_by_id"
  add_foreign_key "action_text_mentions", "users", column: "updated_by_id"
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "addresses", "users", column: "created_by_id"
  add_foreign_key "addresses", "users", column: "updated_by_id"
  add_foreign_key "affiliations", "addresses", column: "organization_address_id", on_delete: :nullify
  add_foreign_key "affiliations", "event_registrations", on_delete: :nullify
  add_foreign_key "affiliations", "organizations"
  add_foreign_key "affiliations", "people"
  add_foreign_key "affiliations", "users", column: "created_by_id"
  add_foreign_key "affiliations", "users", column: "updated_by_id"
  add_foreign_key "age_ranges", "windows_types"
  add_foreign_key "allocations", "allocations", column: "reverted_id"
  add_foreign_key "allocations", "users", column: "created_by_id"
  add_foreign_key "allocations", "users", column: "updated_by_id"
  add_foreign_key "answer_options", "users", column: "created_by_id"
  add_foreign_key "answer_options", "users", column: "updated_by_id"
  add_foreign_key "assets", "users", column: "created_by_id"
  add_foreign_key "assets", "users", column: "updated_by_id"
  add_foreign_key "attachments", "users", column: "created_by_id"
  add_foreign_key "attachments", "users", column: "updated_by_id"
  add_foreign_key "banners", "users", column: "created_by_id"
  add_foreign_key "banners", "users", column: "updated_by_id"
  add_foreign_key "blazer_audits", "blazer_queries", column: "query_id"
  add_foreign_key "blazer_audits", "users"
  add_foreign_key "blazer_checks", "blazer_queries", column: "query_id"
  add_foreign_key "blazer_checks", "users", column: "creator_id"
  add_foreign_key "blazer_dashboard_queries", "blazer_dashboards", column: "dashboard_id"
  add_foreign_key "blazer_dashboard_queries", "blazer_queries", column: "query_id"
  add_foreign_key "blazer_dashboards", "users", column: "creator_id"
  add_foreign_key "blazer_queries", "users", column: "creator_id"
  add_foreign_key "bookmarks", "users"
  add_foreign_key "categories", "category_types"
  add_foreign_key "categories", "users", column: "created_by_id"
  add_foreign_key "categories", "users", column: "updated_by_id"
  add_foreign_key "categorizable_items", "users", column: "created_by_id"
  add_foreign_key "categorizable_items", "users", column: "updated_by_id"
  add_foreign_key "category_types", "users", column: "created_by_id"
  add_foreign_key "category_types", "users", column: "updated_by_id"
  add_foreign_key "comments", "users", column: "created_by_id"
  add_foreign_key "comments", "users", column: "updated_by_id"
  add_foreign_key "community_news", "organizations"
  add_foreign_key "community_news", "people", column: "author_id"
  add_foreign_key "community_news", "users", column: "created_by_id"
  add_foreign_key "community_news", "users", column: "updated_by_id"
  add_foreign_key "community_news", "windows_types"
  add_foreign_key "contact_methods", "addresses"
  add_foreign_key "contact_methods", "users", column: "created_by_id"
  add_foreign_key "contact_methods", "users", column: "updated_by_id"
  add_foreign_key "continuing_education_registrations", "event_registrations"
  add_foreign_key "continuing_education_registrations", "professional_licenses"
  add_foreign_key "discounts", "events"
  add_foreign_key "discounts", "users", column: "created_by_id"
  add_foreign_key "discounts", "users", column: "updated_by_id"
  add_foreign_key "event_attendance_time_entries", "event_registrations"
  add_foreign_key "event_forms", "events"
  add_foreign_key "event_forms", "forms"
  add_foreign_key "event_forms", "users", column: "created_by_id"
  add_foreign_key "event_forms", "users", column: "updated_by_id"
  add_foreign_key "event_registration_checklist_completions", "event_registrations"
  add_foreign_key "event_registration_checklist_completions", "users", column: "completed_by_id"
  add_foreign_key "event_registration_checklist_completions", "users", column: "created_by_id"
  add_foreign_key "event_registration_checklist_completions", "users", column: "updated_by_id"
  add_foreign_key "event_registration_organizations", "event_registrations"
  add_foreign_key "event_registration_organizations", "form_submissions", on_delete: :nullify
  add_foreign_key "event_registration_organizations", "organizations"
  add_foreign_key "event_registration_organizations", "users", column: "created_by_id"
  add_foreign_key "event_registration_organizations", "users", column: "updated_by_id"
  add_foreign_key "event_registrations", "event_registrations", column: "returned_to_registration_id", on_delete: :nullify
  add_foreign_key "event_registrations", "event_registrations", column: "transferred_from_registration_id", on_delete: :nullify
  add_foreign_key "event_registrations", "events"
  add_foreign_key "event_registrations", "people", column: "registrant_id"
  add_foreign_key "event_registrations", "users", column: "created_by_id"
  add_foreign_key "event_registrations", "users", column: "updated_by_id"
  add_foreign_key "event_staffs", "events"
  add_foreign_key "event_staffs", "people"
  add_foreign_key "event_staffs", "users", column: "created_by_id"
  add_foreign_key "event_staffs", "users", column: "updated_by_id"
  add_foreign_key "events", "locations"
  add_foreign_key "events", "users", column: "created_by_id"
  add_foreign_key "events", "users", column: "updated_by_id"
  add_foreign_key "faqs", "users", column: "created_by_id"
  add_foreign_key "faqs", "users", column: "updated_by_id"
  add_foreign_key "features", "users", column: "created_by_id"
  add_foreign_key "features", "users", column: "updated_by_id"
  add_foreign_key "form_answers", "form_fields"
  add_foreign_key "form_answers", "form_submissions"
  add_foreign_key "form_answers", "users", column: "created_by_id"
  add_foreign_key "form_answers", "users", column: "updated_by_id"
  add_foreign_key "form_builders", "users", column: "created_by_id"
  add_foreign_key "form_builders", "users", column: "updated_by_id"
  add_foreign_key "form_builders", "windows_types"
  add_foreign_key "form_completions", "events"
  add_foreign_key "form_completions", "forms"
  add_foreign_key "form_completions", "people"
  add_foreign_key "form_field_answer_options", "answer_options"
  add_foreign_key "form_field_answer_options", "form_fields"
  add_foreign_key "form_field_answer_options", "users", column: "created_by_id"
  add_foreign_key "form_field_answer_options", "users", column: "updated_by_id"
  add_foreign_key "form_field_resources", "form_fields"
  add_foreign_key "form_field_resources", "resources"
  add_foreign_key "form_fields", "forms"
  add_foreign_key "form_fields", "users", column: "created_by_id"
  add_foreign_key "form_fields", "users", column: "updated_by_id"
  add_foreign_key "form_submissions", "events"
  add_foreign_key "form_submissions", "forms"
  add_foreign_key "form_submissions", "people"
  add_foreign_key "form_submissions", "users", column: "created_by_id"
  add_foreign_key "form_submissions", "users", column: "updated_by_id"
  add_foreign_key "forms", "form_builders"
  add_foreign_key "forms", "users", column: "created_by_id"
  add_foreign_key "forms", "users", column: "updated_by_id"
  add_foreign_key "grant_periods", "grants"
  add_foreign_key "grant_periods", "users", column: "created_by_id"
  add_foreign_key "grant_periods", "users", column: "updated_by_id"
  add_foreign_key "invoice_line_items", "invoices"
  add_foreign_key "invoices", "addresses", column: "bill_to_address_id"
  add_foreign_key "invoices", "people", column: "attention_person_id"
  add_foreign_key "locations", "users", column: "created_by_id"
  add_foreign_key "locations", "users", column: "updated_by_id"
  add_foreign_key "media_files", "users", column: "created_by_id"
  add_foreign_key "media_files", "users", column: "updated_by_id"
  add_foreign_key "membership_charge_attempts", "membership_invoices"
  add_foreign_key "membership_charge_attempts", "pay_charges"
  add_foreign_key "membership_invoices", "memberships"
  add_foreign_key "membership_invoices", "users", column: "created_by_id"
  add_foreign_key "membership_invoices", "users", column: "updated_by_id"
  add_foreign_key "memberships", "people"
  add_foreign_key "memberships", "users", column: "created_by_id"
  add_foreign_key "memberships", "users", column: "updated_by_id"
  add_foreign_key "monthly_reports", "affiliations", column: "organization_user_id"
  add_foreign_key "monthly_reports", "organizations"
  add_foreign_key "notifications", "notifications", column: "parent_notification_id"
  add_foreign_key "notifications", "notifications", column: "root_notification_id"
  add_foreign_key "notifications", "people"
  add_foreign_key "notifications", "registration_ticket_callouts", column: "linked_callout_id", on_delete: :nullify
  add_foreign_key "notifications", "resources", column: "linked_resource_id", on_delete: :nullify
  add_foreign_key "notifications", "users", column: "created_by_id"
  add_foreign_key "notifications", "users", column: "sender_id"
  add_foreign_key "notifications", "users", column: "updated_by_id"
  add_foreign_key "organization_obligations", "users", column: "created_by_id"
  add_foreign_key "organization_obligations", "users", column: "updated_by_id"
  add_foreign_key "organization_statuses", "users", column: "created_by_id"
  add_foreign_key "organization_statuses", "users", column: "updated_by_id"
  add_foreign_key "organizations", "locations"
  add_foreign_key "organizations", "organization_statuses"
  add_foreign_key "organizations", "organizations", column: "parent_id"
  add_foreign_key "organizations", "users", column: "created_by_id"
  add_foreign_key "organizations", "users", column: "updated_by_id"
  add_foreign_key "organizations", "windows_types"
  add_foreign_key "other_responses", "form_answers", column: "source_form_answer_id"
  add_foreign_key "other_responses", "users", column: "created_by_id"
  add_foreign_key "other_responses", "users", column: "updated_by_id"
  add_foreign_key "passwordless_tokens", "users"
  add_foreign_key "pay_charges", "pay_customers", column: "customer_id"
  add_foreign_key "pay_charges", "pay_subscriptions", column: "subscription_id"
  add_foreign_key "pay_payment_methods", "pay_customers", column: "customer_id"
  add_foreign_key "pay_subscriptions", "pay_customers", column: "customer_id"
  add_foreign_key "payments", "form_submissions"
  add_foreign_key "payments", "organizations"
  add_foreign_key "payments", "people"
  add_foreign_key "payments", "users", column: "created_by_id"
  add_foreign_key "payments", "users", column: "updated_by_id"
  add_foreign_key "people", "users", column: "created_by_id"
  add_foreign_key "people", "users", column: "updated_by_id"
  add_foreign_key "professional_licenses", "people"
  add_foreign_key "profile_change_requests", "addresses", column: "proposed_organization_address_id", on_delete: :nullify
  add_foreign_key "profile_change_requests", "affiliations"
  add_foreign_key "profile_change_requests", "organizations"
  add_foreign_key "profile_change_requests", "people"
  add_foreign_key "profile_change_requests", "professional_licenses"
  add_foreign_key "profile_change_requests", "users", column: "requested_by_id"
  add_foreign_key "profile_change_requests", "users", column: "reviewed_by_id"
  add_foreign_key "quotable_item_quotes", "quotes"
  add_foreign_key "quotable_item_quotes", "users", column: "created_by_id"
  add_foreign_key "quotable_item_quotes", "users", column: "updated_by_id"
  add_foreign_key "quotes", "people", column: "author_id"
  add_foreign_key "quotes", "users", column: "created_by_id"
  add_foreign_key "quotes", "users", column: "updated_by_id"
  add_foreign_key "quotes", "workshops"
  add_foreign_key "refunds", "users", column: "created_by_id"
  add_foreign_key "refunds", "users", column: "updated_by_id"
  add_foreign_key "registration_ticket_callout_forms", "forms"
  add_foreign_key "registration_ticket_callout_forms", "registration_ticket_callouts", on_delete: :cascade
  add_foreign_key "registration_ticket_callout_resources", "registration_ticket_callouts", on_delete: :cascade
  add_foreign_key "registration_ticket_callout_resources", "resources", on_delete: :cascade
  add_foreign_key "registration_ticket_callout_resources", "users", column: "created_by_id"
  add_foreign_key "registration_ticket_callout_resources", "users", column: "updated_by_id"
  add_foreign_key "registration_ticket_callouts", "events"
  add_foreign_key "registration_ticket_callouts", "users", column: "created_by_id"
  add_foreign_key "registration_ticket_callouts", "users", column: "updated_by_id"
  add_foreign_key "report_form_field_answers", "answer_options"
  add_foreign_key "report_form_field_answers", "form_fields"
  add_foreign_key "report_form_field_answers", "reports"
  add_foreign_key "report_form_field_answers", "users", column: "created_by_id"
  add_foreign_key "report_form_field_answers", "users", column: "updated_by_id"
  add_foreign_key "report_form_field_answers", "workshop_logs"
  add_foreign_key "reports", "organizations"
  add_foreign_key "reports", "people", column: "author_id"
  add_foreign_key "reports", "users", column: "created_by_id"
  add_foreign_key "reports", "users", column: "updated_by_id"
  add_foreign_key "reports", "windows_types"
  add_foreign_key "resources", "organizations"
  add_foreign_key "resources", "people", column: "author_id"
  add_foreign_key "resources", "users", column: "created_by_id"
  add_foreign_key "resources", "users", column: "updated_by_id"
  add_foreign_key "resources", "windows_types"
  add_foreign_key "roles", "users"
  add_foreign_key "roles", "users", column: "created_by_id"
  add_foreign_key "roles", "users", column: "ended_by_id"
  add_foreign_key "roles", "users", column: "updated_by_id"
  add_foreign_key "scholarship_agreement_responses", "scholarships"
  add_foreign_key "scholarship_agreement_responses", "users", column: "created_by_id"
  add_foreign_key "scholarship_agreement_responses", "users", column: "responded_by_id"
  add_foreign_key "scholarship_agreement_responses", "users", column: "updated_by_id"
  add_foreign_key "scholarships", "grant_periods"
  add_foreign_key "scholarships", "grants"
  add_foreign_key "scholarships", "people", column: "recipient_id"
  add_foreign_key "scholarships", "users", column: "created_by_id"
  add_foreign_key "scholarships", "users", column: "updated_by_id"
  add_foreign_key "sectorable_items", "sectors"
  add_foreign_key "sectorable_items", "users", column: "created_by_id"
  add_foreign_key "sectorable_items", "users", column: "updated_by_id"
  add_foreign_key "sectors", "users", column: "created_by_id"
  add_foreign_key "sectors", "users", column: "updated_by_id"
  add_foreign_key "settings", "addresses", column: "remittance_address_id", on_delete: :nullify
  add_foreign_key "settings", "addresses", column: "return_address_id", on_delete: :nullify
  add_foreign_key "settings", "organizations"
  add_foreign_key "settings", "people", column: "ce_administrator_id", on_delete: :nullify
  add_foreign_key "settings", "people", column: "external_payer_person_id", on_delete: :nullify
  add_foreign_key "settings", "people", column: "facilitator_person_id", on_delete: :nullify
  add_foreign_key "settings", "people", column: "info_email_person_id", on_delete: :nullify
  add_foreign_key "settings", "people", column: "no_reply_email_person_id", on_delete: :nullify
  add_foreign_key "settings", "people", column: "participant_credit_person_id", on_delete: :nullify
  add_foreign_key "settings", "people", column: "programs_person_id", on_delete: :nullify
  add_foreign_key "settings", "people", column: "reply_to_email_person_id", on_delete: :nullify
  add_foreign_key "settings", "people", column: "staff_person_id", on_delete: :nullify
  add_foreign_key "settings", "people", column: "trainings_person_id", on_delete: :nullify
  add_foreign_key "settings", "stories", column: "story_share_hero_story_id", on_delete: :nullify
  add_foreign_key "settings", "users", column: "import_user_id", on_delete: :nullify
  add_foreign_key "staff_aliases", "users"
  add_foreign_key "staff_taggings", "staff_tags"
  add_foreign_key "stories", "organizations"
  add_foreign_key "stories", "people", column: "author_id"
  add_foreign_key "stories", "people", column: "co_author_id"
  add_foreign_key "stories", "people", column: "spotlighted_facilitator_id"
  add_foreign_key "stories", "story_ideas"
  add_foreign_key "stories", "users", column: "created_by_id"
  add_foreign_key "stories", "users", column: "updated_by_id"
  add_foreign_key "stories", "windows_types"
  add_foreign_key "stories_workshops", "stories"
  add_foreign_key "stories_workshops", "workshops"
  add_foreign_key "story_ideas", "organizations"
  add_foreign_key "story_ideas", "people", column: "author_id"
  add_foreign_key "story_ideas", "users", column: "created_by_id"
  add_foreign_key "story_ideas", "users", column: "updated_by_id"
  add_foreign_key "story_ideas", "windows_types"
  add_foreign_key "story_ideas_workshops", "story_ideas"
  add_foreign_key "story_ideas_workshops", "workshops"
  add_foreign_key "topic_subscriptions", "events", column: "interested_event_id"
  add_foreign_key "topic_subscriptions", "organizations"
  add_foreign_key "topic_subscriptions", "people"
  add_foreign_key "topic_subscriptions", "topic_subscription_types"
  add_foreign_key "user_form_form_fields", "form_fields"
  add_foreign_key "user_form_form_fields", "user_forms"
  add_foreign_key "user_form_form_fields", "users", column: "created_by_id"
  add_foreign_key "user_form_form_fields", "users", column: "updated_by_id"
  add_foreign_key "user_forms", "forms"
  add_foreign_key "user_forms", "users"
  add_foreign_key "user_forms", "users", column: "created_by_id"
  add_foreign_key "user_forms", "users", column: "updated_by_id"
  add_foreign_key "user_permissions", "permissions"
  add_foreign_key "user_permissions", "users"
  add_foreign_key "users", "events", column: "favorite_event_id"
  add_foreign_key "users", "people"
  add_foreign_key "users", "users", column: "created_by_id"
  add_foreign_key "users", "users", column: "updated_by_id"
  add_foreign_key "video_recordings", "people", column: "author_id"
  add_foreign_key "video_recordings", "users", column: "created_by_id"
  add_foreign_key "video_recordings", "users", column: "updated_by_id"
  add_foreign_key "windows_types", "users", column: "created_by_id"
  add_foreign_key "windows_types", "users", column: "updated_by_id"
  add_foreign_key "workshop_age_ranges", "age_ranges"
  add_foreign_key "workshop_age_ranges", "workshops"
  add_foreign_key "workshop_ideas", "organizations"
  add_foreign_key "workshop_ideas", "people", column: "author_id"
  add_foreign_key "workshop_ideas", "users", column: "created_by_id"
  add_foreign_key "workshop_ideas", "users", column: "updated_by_id"
  add_foreign_key "workshop_ideas", "windows_types"
  add_foreign_key "workshop_logs", "organizations"
  add_foreign_key "workshop_logs", "people", column: "author_id"
  add_foreign_key "workshop_logs", "users", column: "created_by_id"
  add_foreign_key "workshop_logs", "users", column: "updated_by_id"
  add_foreign_key "workshop_logs", "windows_types"
  add_foreign_key "workshop_logs", "workshops"
  add_foreign_key "workshop_series_memberships", "users", column: "created_by_id"
  add_foreign_key "workshop_series_memberships", "users", column: "updated_by_id"
  add_foreign_key "workshop_series_memberships", "workshops", column: "workshop_child_id"
  add_foreign_key "workshop_series_memberships", "workshops", column: "workshop_parent_id"
  add_foreign_key "workshop_variation_ideas", "organizations"
  add_foreign_key "workshop_variation_ideas", "people", column: "author_id"
  add_foreign_key "workshop_variation_ideas", "users", column: "created_by_id"
  add_foreign_key "workshop_variation_ideas", "users", column: "updated_by_id"
  add_foreign_key "workshop_variation_ideas", "windows_types"
  add_foreign_key "workshop_variation_ideas", "workshops"
  add_foreign_key "workshop_variations", "organizations"
  add_foreign_key "workshop_variations", "people", column: "author_id"
  add_foreign_key "workshop_variations", "users", column: "created_by_id"
  add_foreign_key "workshop_variations", "users", column: "updated_by_id"
  add_foreign_key "workshop_variations", "windows_types"
  add_foreign_key "workshop_variations", "workshop_variation_ideas"
  add_foreign_key "workshop_variations", "workshops"
  add_foreign_key "workshops", "organizations"
  add_foreign_key "workshops", "people", column: "author_id"
  add_foreign_key "workshops", "users", column: "created_by_id"
  add_foreign_key "workshops", "users", column: "updated_by_id"
  add_foreign_key "workshops", "windows_types"
  add_foreign_key "workshops", "workshop_ideas"
end
