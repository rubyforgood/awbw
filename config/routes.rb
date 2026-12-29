Rails.application.routes.draw do
  get "up/jobs", to: "health_checks#jobs", as: :jobs_health_check

  mount LetterOpenerWeb::Engine, at: "/letter_opener" if Rails.env.development?

  resources :primary_assets
  resources :rich_text_assets
  resources :invoices

  get "/addresses/options", to: "addresses#options"
  get "/addresses/dedupe_index", to: "addresses#dedupe_index", as: :dedupe_index_addresses
  get "/addresses/dedupe_preview", to: "addresses#dedupe_preview", as: :dedupe_preview_addresses
  post "/addresses/dedupe_perform", to: "addresses#dedupe_perform", as: :dedupe_perform_addresses
  post "/addresses/dedupe_dismiss", to: "addresses#dedupe_dismiss", as: :dedupe_dismiss_addresses
  delete "/addresses/dedupe_restore", to: "addresses#dedupe_restore", as: :dedupe_restore_addresses
  patch "/addresses/dedupe_update_keep", to: "addresses#dedupe_update_keep", as: :dedupe_update_keep_addresses
  post "/addresses/dedupe_perform_owner", to: "addresses#dedupe_perform_owner", as: :dedupe_perform_owner_addresses

  authenticate :user, ->(user) { user.super_user? } do
    mount Blazer::Engine, at: "blazer"
  end
  devise_for :users,
             controllers: { registrations: "registrations",
                            confirmations: "confirmations",
                            passwords: "passwords",
                            unlocks: "unlocks" }
  devise_scope :user do
    get "/confirm/:confirmation_token", to: "confirmations#show", as: :confirm
  end
  get "users/change_password", to: "users#change_password", as: "change_password"
  post "users/update_password", to: "users#update_password", as: "update_password"
  get "welcome/:welcome_instructions_token", to: "welcome#show", as: "user_welcome"
  patch "welcome/:welcome_instructions_token", to: "welcome#update", as: "user_welcome_update"
  resources :users, only: [ :new, :index, :show, :edit, :update, :create, :destroy ] do
    collection do
      get :check_duplicates
      get :flow_diagram
      get :dedupe_index
      get :dedupe_preview
      post :dedupe_perform
      post :dedupe_dismiss
      delete :dedupe_restore
      patch :dedupe_update_keep
    end
    member do
      post :send_reset_password_instructions
      post :send_welcome_instructions
      post :toggle_lock_status
      post :confirm_email
      get :confirm_email_change
      post :process_email_change
      get :confirm_email_manual
      post :process_email_manual
    end
    resources :comments, only: [ :create, :update ]
  end

  get "contact_us", to: "contact_us#index"
  post "contact_us", to: "contact_us#create"

  get "taggings", to: "taggings#index", as: "taggings"
  get "taggings/matrix", to: "taggings#matrix", as: "taggings_matrix"
  get "tags", to: "tags#index", as: "tags"
  get "tags/sectors", to: "tags#sectors", as: "tags_sectors"
  get "tags/categories", to: "tags#categories", as: "tags_categories"

  namespace :admin do
    get "/",                         to: "home#index" # admin home page
    get "home/action_buttons",       to: "home#action_buttons", as: "home_action_buttons"
    get "activities/events",         to: "ahoy_activities#index", as: "activities_events"
    get "activities/events/:id",    to: "ahoy_activities#show", as: "activities_event"
    get "activities/visits",         to: "ahoy_activities#visits", as: "activities_visits"
    get "activities/charts",         to: "ahoy_activities#charts", as: "activities_charts"
    get "activities/counts",         to: "analytics#index", as: "activities_counts"
    post "activities/counts/print",  to: "analytics#print", as: "analytics_print"
    get "settings",                  to: "settings#edit", as: "settings"
    patch "settings",                to: "settings#update"
    get "data_health",               to: "data_health#index", as: "data_health"
    get "data_health/worklists",     to: "data_health#worklists", as: "data_health_worklists"
    get "data_health/:check/rows",   to: "data_health#rows", as: "data_health_rows"
    post "data_health/:check/repair", to: "data_health#repair", as: "data_health_repair"
    post "data_health/retry_interrupted_jobs", to: "data_health#retry_interrupted_jobs", as: "data_health_retry_interrupted_jobs"
    get "resource_roles",            to: "resource_roles#show", as: "resource_roles"
    patch "resource_roles",          to: "resource_roles#update"
    get "resource_roles/:slot/preview", to: "resource_roles#preview", as: "resource_role_preview"
    patch "resource_roles/:slot/preview", to: "resource_roles#save_preview"
    get "certificate_settings",      to: redirect("/admin/resource_roles")
  end

  resources :fm_archives, only: [ :index, :show ]

  namespace :comments do
    resources :record_sections, only: [ :new, :create, :show, :edit, :update, :destroy ]
  end
  resources :comments, only: [ :index, :update, :destroy ]

  resources :banners
  resources :bookmarks do
    post :search
    collection do
      get :tally
      get :personal
    end
  end
  resources :category_types
  resources :staff_tags
  resources :staff_taggings, only: [ :index, :new, :create, :edit, :update, :destroy ] do
    member do
      patch :toggle_marked
      patch :save_note
    end
  end
  resources :categories do
    collection do
      get :dedupe_index
      get :dedupe_preview
      post :dedupe_perform
      post :dedupe_dismiss
      delete :dedupe_restore
      patch :dedupe_update_keep
    end
  end
  resources :community_news
  # Public pretty-URL for a standalone, published form — fillable with no account.
  get "f/:slug", to: "public_forms#show", as: :public_form
  post "f/:slug", to: "public_forms#create"
  get "f/:slug/thank-you", to: "public_forms#thank_you", as: :thank_you_public_form
  get "bulk_payment/:slug", to: "events/bulk_payment_form_submissions#ticket", as: :bulk_payment_ticket
  post "bulk_payment/:slug/resend_confirmation", to: "events/bulk_payment_form_submissions#resend_confirmation", as: :bulk_payment_resend_confirmation
  get "registration/:slug", to: "events/registrations#show", as: :registration_ticket
  get "registration/:slug/invoice", to: "events/registrations#invoice", as: :registration_invoice
  get "registration/:slug/receipt", to: "events/registrations#receipt", as: :registration_receipt
  get "registration/:slug/scholarship", to: "events/callouts#scholarship", as: :registration_scholarship
  get "registration/:slug/scholarship/application", to: "events/callouts#scholarship_application", as: :registration_scholarship_application
  post "registration/:slug/scholarship/application", to: "events/callouts#submit_scholarship_application"
  post "registration/:slug/scholarship/agreement", to: "events/callouts#sign_agreement", as: :registration_scholarship_agreement
  post "registration/:slug/scholarship/decline", to: "events/callouts#decline_agreement", as: :registration_scholarship_decline
  post "registration/:slug/scholarship/request-support", to: "events/callouts#request_scholarship_support", as: :registration_scholarship_request_support
  get "registration/:slug/faq", to: "events/callouts#faq", as: :registration_faq
  get "registration/:slug/payment", to: "events/callouts#payment", as: :registration_payment
  get "registration/:slug/certificate", to: "events/callouts#certificate", as: :registration_certificate
  get "registration/:slug/ce", to: "events/callouts#ce", as: :registration_ce
  get "registration/:slug/ce/certificate/:ce_registration_id", to: "events/callouts#ce_certificate", as: :registration_ce_certificate
  post "registration/:slug/ce/license", to: "events/callouts#update_ce_license", as: :registration_ce_license
  post "registration/:slug/ce/request", to: "events/callouts#request_ce", as: :registration_ce_request
  post "registration/:slug/ce/pay", to: "events/callouts#pay_ce", as: :registration_ce_pay
  post "registration/:slug/ce/sign-in", to: "events/callouts#sign_in_ce", as: :registration_ce_sign_in
  post "registration/:slug/ce/sign-out", to: "events/callouts#sign_out_ce", as: :registration_ce_sign_out
  patch "registration/:slug/ce/attendance", to: "events/callouts#update_ce_attendance", as: :registration_ce_attendance
  get "registration/:slug/handouts", to: "events/callouts#handouts", as: :registration_handouts
  get "registration/:slug/resource/:resource_id", to: "events/callouts#resource", as: :registration_resource
  get "registration/:slug/callouts/:callout_id", to: "events/callouts#go", as: :registration_callout_link
  get "registration/:slug/videoconference", to: "events/callouts#videoconference", as: :registration_videoconference
  get "registration/:slug/staff", to: "events/callouts#staff", as: :registration_staff
  get "registration/:slug/forms/:callout_id", to: "events/callouts#callout", as: :registration_callout_form
  post "registration/:slug/forms/:callout_id/:form_id", to: "events/callouts#submit_callout", as: :registration_callout_form_submit
  post "registration/:slug/resend_confirmation", to: "events/registrations#resend_confirmation", as: :registration_resend_confirmation
  post "registration/:slug/cancel", to: "events/registrations#cancel", as: :registration_cancel
  post "registration/:slug/reactivate", to: "events/registrations#reactivate", as: :registration_reactivate
  post "registration/:slug/pay", to: "events/registrations#pay", as: :registration_pay
  resource :event_registration_import, only: %i[new create], path: "event_registrations/import",
                                       controller: "event_registration_imports" do
    get :template
    post :confirm
  end
  resources :event_registrations do
    collection do
      get :dedupe_index
      get :dedupe_preview
      post :dedupe_perform
      post :dedupe_dismiss
      delete :dedupe_restore
      patch :dedupe_update_keep
    end
    member do
      get :confirm
      post :process_confirm
      get :transfer
      post :process_transfer
      patch :revert_transfer
      patch :update_status_before_transfer
      get :link_organization
      post :select_organization
      post :create_organization
      delete :unlink_organization
      patch :update_onboarding
      patch :toggle_certificate_issued
      patch :toggle_ce_certificate_issued
      patch :update_attendance
      patch :toggle_post_survey
    end
    resources :comments, only: [ :create, :update ]
  end
  resources :topic_subscriptions, except: [ :show ] do
    collection do
      get :email_addresses
    end
    member do
      patch :unsubscribe
      patch :resubscribe
      patch :toggle_marked
      patch :save_note
    end
    resources :comments, only: [ :create, :update ]
  end
  resources :topic_subscription_types, except: [ :show ] do
    member do
      patch :archive
      patch :unarchive
    end
  end
  resources :forms do
    collection do
      get :smart_form_settings
    end
    member do
      get :results
      post :copy
      patch :reorder_field
      put :reorder_fields
      get :edit_sections
      patch :update_sections
    end
  end
  resources :form_submissions, only: [ :index, :show ] do
    member do
      get :changes
      get :link_organization
      post :select_organization
      post :create_organization
    end
  end
  resources :bulk_payments, only: [ :index ]
  resources :form_answers, only: [ :index ]
  resources :grants do
    resources :grant_periods, only: %i[new create edit update destroy], shallow: true
  end
  resources :grant_periods, only: %i[index new create]
  resources :funders, only: [ :index ]
  get "funder/:slug", to: "funder_pages#show", as: :funder_page
  post "funder/:slug/unlock", to: "funder_pages#unlock", as: :funder_page_unlock
  get "funder/:slug/grants/:grant_id", to: "funder_pages#grant", as: :funder_page_grant
  get "funder/:slug/grants/:grant_id/people/:person_id", to: "funder_pages#person", as: :funder_page_person
  resources :scholarships, only: [ :index, :new, :create, :show, :edit, :update, :destroy ] do
    member do
      patch :toggle_tasks
      post :reoffer
    end
    resources :comments, only: [ :create, :update ]
  end
  resources :continuing_education_registrations, only: [ :index, :show, :new, :create, :edit, :update, :destroy ] do
    resources :comments, only: [ :create, :update ]
  end
  # The admin-only browse index plus standalone new/edit flows. (Licenses can
  # also be edited inline on the person + CE forms.)
  resources :professional_licenses, only: [ :index, :new, :create, :edit, :update ]
  resources :event_staffs, only: %i[ index new create edit update destroy ]
  resources :discounts, only: [ :create, :show, :destroy ] do
    collection do
      post :allocation_form
    end
  end
  resources :events do
    collection do
      get :revenue
      get :participation
      get :reports
      get :scholarships
      get :program_statuses
      get :attendees
      get :signins
      get :templates_gallery
    end
    member do
      get :dashboard
      get :attendance
      get :sample_ticket
      # Admin-only in-memory previews of the behavioral built-in callout pages,
      # linked from the sample ticket. They reuse Events::CalloutsController's
      # actions/views with an unsaved sample registration (see its sample mode).
      get "sample_ticket/payment", to: "events/callouts#payment", defaults: { sample: "1" }, as: :sample_payment
      get "sample_ticket/certificate", to: "events/callouts#certificate", defaults: { sample: "1" }, as: :sample_certificate
      get "sample_ticket/scholarship", to: "events/callouts#scholarship", defaults: { sample: "1" }, as: :sample_scholarship
      get "sample_ticket/ce", to: "events/callouts#ce", defaults: { sample: "1" }, as: :sample_ce
      get "sample_ticket/ce_certificate", to: "events/callouts#ce_certificate", defaults: { sample: "1" }, as: :sample_ce_certificate
      get "sample_ticket/videoconference", to: "events/callouts#videoconference", defaults: { sample: "1" }, as: :sample_videoconference
      get "sample_ticket/staff", to: "events/callouts#staff", defaults: { sample: "1" }, as: :sample_staff
      get :registrants
      get :roster
      get :onboarding
      get :staff
      get "staff/edit", action: :edit_staff, as: :edit_staff
      patch "staff", action: :update_staff
      get :recipients
      post :feature_recipient_shoutout
      get :bulk_payments, to: "events/bulk_payments#index"
      get :preview_reminder
      patch :preview
      post :copy_registration_form
      post :confirm_reminder
      post :send_reminder
      post :allocate_bulk_payment, to: "events/bulk_payments#allocate"
      post :bulk_payments, to: "events/bulk_payments#create"
      post :link_bulk_payment, to: "events/bulk_payments#link"
      delete :unlink_bulk_payment, to: "events/bulk_payments#unlink"
    end
    resources :registration_ticket_callouts, only: [ :show, :update ] do
      member do
        post :submit_form
      end
    end
    resource :registrations, only: %i[ create ], module: :events, as: :registrant_registration
    resource :public_registration, only: [ :new, :create, :show ], module: :events
    resource :bulk_payment, only: [ :new, :create, :show ], controller: "events/bulk_payment_form_submissions"
    resource :invoice, only: [ :show ], module: :events
    resource :copy, only: %i[ new create ], module: :events
    get "form_submissions/:person_id", to: "events/form_submissions#show", as: :registrant_submissions
  end
  resources :author_credit_divergences, only: :index do
    collection do
      patch :update_person
      patch :update_item
      patch :assign_author
    end
  end
  resources :people do
    collection do
      get :check_duplicates
      get :email_addresses
      get :dedupe_index
      get :dedupe_preview
      post :dedupe_perform
      post :dedupe_dismiss
      delete :dedupe_restore
      patch :dedupe_update_keep
    end
    member do
      get :workshop_logs
      get :checkout
      get :bio
      get :all_comments
      post :send_form_link
    end
    resources :comments, only: [ :create, :update ]
    resources :memberships, only: [ :index, :new, :create ], controller: "people/memberships"
    resource :billing_portal, only: [ :create ], controller: "people/billing_portals"
    resource :snapshot, only: [ :show ], controller: "people/snapshots"
  end
  resources :comments_and_communications, only: [ :index, :show ] do
    collection do
      get :composers
    end
  end
  resources :faqs
  get "transfer_guide", to: "transfer_guide#show", as: :transfer_guide
  resources :features do
    collection do
      post :import
    end
  end
  resources :other_responses, only: [ :index, :update ] do
    collection do
      post :promote
      post :curate
    end
  end
  namespace :notifications do
    resources :record_sections, only: [ :new, :create, :show, :edit, :update ]
  end
  resources :notifications, only: [ :index, :new, :create, :show, :update ] do
    member do
      post :resend
    end
  end
  resources :profile_change_requests, only: [ :index, :new, :create, :edit, :update ] do
    member do
      post :approve
      post :decline
      post :resolve
    end
  end
  # Friendly alias — the feature is called "Communications" in the UI, but the
  # controller and routes stay :notifications. Redirect, preserving any filters.
  get "communications", to: redirect { |_params, req| [ "/notifications", req.query_string.presence ].compact.join("?") }, as: :communications
  resources :organizations do
    collection do
      get :check_duplicates
      get :dedupe_index
      get :dedupe_preview
      post :dedupe_perform
      post :dedupe_dismiss
      delete :dedupe_restore
      patch :dedupe_update_keep
    end
    member do
      get :populations_served
      get :workshop_logs
    end
    resources :comments, only: [ :create, :update ]
    resources :workshop_monthly_reports, only: :index
    resource :snapshot, only: [ :show ], controller: "organizations/snapshots"
  end
  resources :payments, only: [ :new, :create, :show, :index, :edit, :update ] do
    collection do
      post :allocation_form
      get :new_checkout_link
      post :create_checkout_link
    end
    resource :reconciliation_acknowledgement, only: [ :create, :destroy ],
             controller: "payments/reconciliation_acknowledgements"
  end
  resources :allocations, only: [ :new, :create, :index ] do
    post :revert, on: :member
  end

  resources :membership_reports, only: :index

  resources :memberships, only: [ :index, :show, :edit, :update, :destroy ] do
    collection do
      get "bulk_actions/:action_key", to: "memberships/bulk_actions#new",
          as: :bulk_action
      post "bulk_actions/:action_key", to: "memberships/bulk_actions#create",
           as: :perform_bulk_action
    end

    resources :membership_invoices, only: [ :new, :create ]
    resource :renewal, only: [ :update ], controller: "memberships/renewals"
    resource :next_year, only: [ :destroy ], controller: "memberships/next_years"
    resource :lock, only: [ :destroy ], controller: "memberships/locks"
    resource :autopayments, only: [ :create, :destroy ], controller: "memberships/autopayments"
  end

  resources :membership_invoices, only: [ :index, :show, :edit, :update, :destroy ] do
    get :receipt, on: :member
    resource :checkout, only: [ :create ], controller: "membership_invoices/checkouts"
    post :subscribe, on: :member, to: "membership_invoices/subscribe_checkouts#create"
    get :cancel_checkout, on: :member, to: "membership_invoices/checkouts#cancel"
    resource :reconciliation, only: [ :show, :create, :destroy ],
             controller: "membership_invoices/reconciliations"
  end

  namespace :memberships do
    resources :public_invoices, only: :show, param: :token do
      post :checkout, on: :member, to: "public_invoices/checkouts#create"
      get :cancel_checkout, on: :member, to: "public_invoices/checkouts#cancel"
    end
  end

  resources :refunds, only: [ :new, :create, :show ]
  resources :organization_statuses
  resources :facilitator_counts, only: :index
  resources :affiliations, only: [ :index, :edit, :update, :destroy ] do
    get :dedupe_index, on: :collection
    post :dedupe_perform, on: :collection
    patch :save_inline, on: :member
    patch :save_note, on: :member
  end
  resources :quotes

  resources :workshop_monthly_reports, only: [ :index, :show ], constraints: { id: /\d+/ }
  get "monthly_reports", to: redirect(path: "/workshop_monthly_reports")
  get "monthly_reports/:id", to: redirect("/workshop_monthly_reports/%{id}"), constraints: { id: /\d+/ }

  resources :resources do
    get :download
  end
  resources :sectors do
    collection do
      get :dedupe_index
      get :dedupe_preview
      post :dedupe_perform
      post :dedupe_dismiss
      delete :dedupe_restore
      patch :dedupe_update_keep
    end
  end
  get "search/:model", to: "search#index"
  resources :story_ideas
  resource :story_import, only: %i[new create], path: "stories/import",
                          controller: "story_imports" do
    get :template
    post :confirm
  end
  resources :stories
  get "story_share/admin", to: "story_share_admin#show", as: :story_share_admin
  match "story_share/admin/reorder/:id", to: "story_share_admin#reorder", via: [ :put, :patch ], as: :story_share_admin_reorder
  post "story_share/admin/add", to: "story_share_admin#add", as: :story_share_admin_add
  delete "story_share/admin/remove", to: "story_share_admin#remove", as: :story_share_admin_remove
  patch "story_share/admin/hero_story", to: "story_share_admin#update_hero_story", as: :story_share_admin_hero_story
  match "story_share/admin/toggle_home_section/:id", to: "story_share_admin#toggle_home_section", via: [ :put, :patch ], as: :story_share_admin_toggle_home_section
  resources :story_shares, path: "story_share", only: [ :index, :show, :new ]
  resources :video_recordings
  resources :user_forms
  resources :windows_types
  resources :workshop_ideas
  resources :workshop_logs

  resources :workshop_variation_ideas
  resources :workshop_variations
  resources :workshops do
    collection do
      get :dedupe_index
      get :dedupe_preview
      post :dedupe_perform
      post :dedupe_dismiss
      delete :dedupe_restore
      patch :dedupe_update_keep
    end
    resources :comments, only: [ :create, :update ]
  end

  resources :workshop_mentions, only: [ :index ]
  resources :resource_mentions, only: [ :index ]
  resources :rich_text_asset_mentions, only: [ :index ]
  resources :event_mentions, only: [ :index ]

  namespace :home do
    resources :workshops, only: :index
    resources :resources, only: :index
    resources :stories, only: :index
    resources :community_news, only: :index
    resources :events, only: :index
    resources :video_recordings, only: :index
  end

  namespace :api do
    namespace :v1 do
      resources :featured_stories, only: :index
    end
  end

  root to: "home#index"
end
