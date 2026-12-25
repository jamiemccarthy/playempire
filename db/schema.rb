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

ActiveRecord::Schema[8.1].define(version: 2026_12_25_120200) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "vector"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "ahoy_events", force: :cascade do |t|
    t.string "name"
    t.jsonb "properties"
    t.datetime "time"
    t.bigint "user_id"
    t.bigint "visit_id"
    t.index ["name", "time"], name: "index_ahoy_events_on_name_and_time"
    t.index ["properties"], name: "index_ahoy_events_on_properties", opclass: :jsonb_path_ops, using: :gin
    t.index ["user_id"], name: "index_ahoy_events_on_user_id"
    t.index ["visit_id"], name: "index_ahoy_events_on_visit_id"
  end

  create_table "ahoy_visits", force: :cascade do |t|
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

  create_table "blocks", force: :cascade do |t|
    t.bigint "blocker_id", null: false
    t.bigint "blocked_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blocked_id"], name: "index_blocks_on_blocked_id"
    t.index ["blocker_id", "blocked_id"], name: "index_blocks_on_blocker_id_and_blocked_id", unique: true
  end

  create_table "commands", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.bigint "country_id", null: false
    t.integer "sequence", null: false
    t.datetime "issued_at", null: false
    t.integer "turn"
    t.integer "kind", default: 0, null: false
    t.text "command", null: false
    t.binary "output", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["country_id"], name: "index_commands_on_country_id"
    t.index ["game_id", "country_id", "issued_at"], name: "index_commands_on_game_id_and_country_id_and_issued_at"
    t.index ["game_id", "country_id", "sequence"], name: "index_commands_on_game_id_and_country_id_and_sequence", unique: true
    t.index ["game_id", "turn"], name: "index_commands_on_game_id_and_turn"
  end

  create_table "container_restarts", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.integer "restart_count", null: false
    t.integer "restarts", null: false
    t.datetime "created_at", null: false
    t.index ["game_id", "created_at"], name: "index_container_restarts_on_game_id_and_created_at"
    t.check_constraint "restart_count >= 0", name: "container_restarts_restart_count_non_negative"
    t.check_constraint "restarts >= 0", name: "container_restarts_restarts_non_negative"
  end

  create_table "countries", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.bigint "user_id"
    t.integer "number", null: false
    t.string "name", limit: 19, null: false
    t.text "empire_password", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "capital_x"
    t.integer "capital_y"
    t.datetime "claimed_at"
    t.datetime "renamed_at"
    t.datetime "broke_sanctuary_at"
    t.text "starvation_output"
    t.integer "starvation_turn"
    t.datetime "starvation_read_at"
    t.integer "last_seen_turn"
    t.datetime "last_seen_at"
    t.datetime "checklist_dismissed_at"
    t.datetime "sector_table_viewed_at"
    t.index ["game_id", "name"], name: "index_countries_on_game_id_and_name", unique: true
    t.index ["game_id", "number"], name: "index_countries_on_game_id_and_number", unique: true
    t.index ["game_id", "user_id"], name: "index_countries_on_game_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_countries_on_user_id"
  end

  create_table "email_addresses", force: :cascade do |t|
    t.string "hmac", null: false
    t.text "address", null: false
    t.datetime "verified_at"
    t.datetime "disabled_at"
    t.string "disabled_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hmac"], name: "index_email_addresses_on_hmac", unique: true
  end

  create_table "flipper_features", force: :cascade do |t|
    t.string "key", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_flipper_features_on_key", unique: true
  end

  create_table "flipper_gates", force: :cascade do |t|
    t.string "feature_key", null: false
    t.string "key", null: false
    t.text "value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["feature_key", "key", "value"], name: "index_flipper_gates_on_feature_key_and_key_and_value", unique: true
  end

  create_table "forum_categories", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_forum_categories_on_name", unique: true
  end

  create_table "forum_posts", force: :cascade do |t|
    t.bigint "thread_id", null: false
    t.bigint "author_id", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_forum_posts_on_author_id"
    t.index ["thread_id"], name: "index_forum_posts_on_thread_id"
  end

  create_table "forum_threads", force: :cascade do |t|
    t.bigint "category_id", null: false
    t.bigint "author_id", null: false
    t.string "title", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_forum_threads_on_author_id"
    t.index ["category_id"], name: "index_forum_threads_on_category_id"
  end

  create_table "game_configs", primary_key: "game_id", id: :bigint, default: nil, force: :cascade do |t|
    t.text "econfig"
    t.text "ship_types"
    t.text "schedule"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "game_reservations", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.bigint "user_id", null: false
    t.string "country_name", limit: 19, null: false
    t.datetime "reminded_at"
    t.datetime "cancelled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cancelled_at"], name: "index_game_reservations_on_cancelled_at"
    t.index ["game_id", "user_id"], name: "index_game_reservations_active_unique", unique: true, where: "(cancelled_at IS NULL)"
    t.index ["game_id"], name: "index_game_reservations_on_game_id"
    t.index ["user_id"], name: "index_game_reservations_on_user_id"
  end

  create_table "games", force: :cascade do |t|
    t.string "name", null: false
    t.string "status", default: "pending", null: false
    t.integer "world_x", default: 64, null: false
    t.integer "world_y", default: 32, null: false
    t.integer "etu_per_update", default: 60, null: false
    t.integer "max_btus", default: 640, null: false
    t.boolean "blitz", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "deity_password"
    t.datetime "set_up_at"
    t.string "empire_host"
    t.integer "empire_port"
    t.string "container_name"
    t.string "ending_rule"
    t.datetime "finished_at"
    t.string "ending_reason"
    t.jsonb "standings"
    t.datetime "starts_at"
    t.datetime "ends_at"
    t.integer "reminder_offset_minutes", default: 1440, null: false
    t.integer "turn"
    t.datetime "next_update_at"
    t.integer "ending_checked_turn"
    t.datetime "last_update_at"
    t.bigint "finished_by_id"
    t.integer "update_minutes"
    t.datetime "deity_locked_until"
    t.string "deity_lock_token"
    t.datetime "backup_uploaded_at"
    t.string "status_before_stop"
    t.jsonb "settings", default: {}, null: false
    t.bigint "created_by_id"
    t.string "server_image"
    t.datetime "idle_warned_at"
    t.index ["created_by_id"], name: "index_games_on_created_by_id"
    t.index ["finished_by_id"], name: "index_games_on_finished_by_id"
    t.index ["name"], name: "index_games_on_name", unique: true
    t.check_constraint "etu_per_update > 0", name: "games_etu_per_update_positive"
    t.check_constraint "max_btus > 0", name: "games_max_btus_positive"
    t.check_constraint "status_before_stop::text = ANY (ARRAY['pending'::character varying, 'running'::character varying]::text[])", name: "games_status_before_stop_values"
    t.check_constraint "update_minutes > 0", name: "games_update_minutes_positive"
    t.check_constraint "world_x > 0", name: "games_world_x_positive"
    t.check_constraint "world_y > 0", name: "games_world_y_positive"
  end

  add_check_constraint "games", "empire_port > 0 AND empire_port < 65536", name: "games_empire_port_range", validate: false
  add_check_constraint "games", "reminder_offset_minutes >= 0", name: "games_reminder_offset_minutes_non_negative", validate: false

  create_table "message_deliveries", force: :cascade do |t|
    t.bigint "message_id", null: false
    t.bigint "recipient_id", null: false
    t.datetime "read_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id", "recipient_id"], name: "index_message_deliveries_on_message_id_and_recipient_id", unique: true
    t.index ["recipient_id", "created_at"], name: "index_message_deliveries_on_recipient_id_and_created_at"
    t.index ["recipient_id", "read_at"], name: "index_message_deliveries_on_recipient_id_and_read_at"
  end

  create_table "messages", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.bigint "sender_id", null: false
    t.integer "kind", default: 0, null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "addressed_to", default: [], null: false, array: true
    t.index ["game_id"], name: "index_messages_on_game_id"
    t.index ["sender_id"], name: "index_messages_on_sender_id"
  end

  create_table "password_resets", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "consumed_at"
    t.string "ip_address"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token_digest"], name: "index_password_resets_on_token_digest", unique: true
    t.index ["user_id"], name: "index_password_resets_on_user_id"
  end

  create_table "planned_capitals", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.integer "number", null: false
    t.integer "x", null: false
    t.integer "y", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["game_id", "number"], name: "index_planned_capitals_on_game_id_and_number", unique: true
    t.check_constraint "number > 0", name: "planned_capitals_number_positive"
  end

  create_table "reports", force: :cascade do |t|
    t.bigint "game_id"
    t.bigint "reporter_id", null: false
    t.text "body", null: false
    t.string "sender_name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "resolved_at"
    t.string "reportable_type"
    t.bigint "reportable_id"
    t.index ["game_id"], name: "index_reports_on_game_id"
    t.index ["reportable_type", "reportable_id"], name: "index_reports_on_reportable"
    t.index ["reporter_id"], name: "index_reports_on_reporter_id"
  end

  create_table "scrollbacks", force: :cascade do |t|
    t.bigint "country_id", null: false
    t.text "recent", default: "", null: false
    t.binary "archive"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "archived_bytes", default: 0, null: false
    t.index ["country_id"], name: "index_scrollbacks_on_country_id", unique: true
  end

  create_table "serious_matches", force: :cascade do |t|
    t.bigint "game_id"
    t.string "word", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "resolved_at"
    t.string "recordable_type", null: false
    t.bigint "recordable_id", null: false
    t.index ["game_id", "created_at"], name: "index_serious_matches_on_game_id_and_created_at"
    t.index ["recordable_type", "recordable_id"], name: "index_serious_matches_on_recordable"
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "ip_address"
    t.string "user_agent", limit: 1024
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "last_used_at"], name: "index_sessions_on_user_id_and_last_used_at"
  end

  create_table "signup_sessions", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "token_digest", null: false
    t.string "password_digest"
    t.datetime "expires_at", null: false
    t.string "ip_address"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_signup_sessions_on_email_address"
    t.index ["token_digest"], name: "index_signup_sessions_on_token_digest", unique: true
  end

  create_table "slices", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.integer "centre_x", null: false
    t.integer "centre_y", null: false
    t.integer "turn_from", null: false
    t.integer "turn_to", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "size", default: 5, null: false
    t.index ["game_id", "centre_x", "centre_y", "size", "turn_from", "turn_to"], name: "index_slices_on_game_window_and_turns", unique: true
  end

  create_table "solid_cable_messages", force: :cascade do |t|
    t.binary "channel", null: false
    t.binary "payload", null: false
    t.datetime "created_at", null: false
    t.bigint "channel_hash", null: false
    t.index ["channel"], name: "index_solid_cable_messages_on_channel"
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.binary "key", null: false
    t.binary "value", null: false
    t.datetime "created_at", null: false
    t.bigint "key_hash", null: false
    t.integer "byte_size", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.bigint "email_address_id", null: false
    t.string "password_digest", null: false
    t.datetime "last_password_reset_sent_at"
    t.datetime "last_login_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "admin", default: false, null: false
    t.boolean "pause_alerts", default: false, null: false
    t.boolean "mask_language", default: true, null: false
    t.string "display_name"
    t.integer "max_pending_or_running_games", default: 2, null: false
    t.index "lower((display_name)::text)", name: "index_users_on_lower_display_name", unique: true
    t.index ["email_address_id"], name: "index_users_on_email_address_id", unique: true
    t.check_constraint "max_pending_or_running_games >= 0", name: "users_max_pending_or_running_games_non_negative"
  end

  create_table "words", force: :cascade do |t|
    t.integer "kind", default: 0, null: false
    t.string "word", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["kind", "word"], name: "index_words_on_kind_and_word", unique: true
  end

  create_table "world_snapshots", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.integer "turn", null: false
    t.datetime "captured_at", null: false
    t.integer "kind", default: 0, null: false
    t.binary "data", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["game_id", "kind", "turn"], name: "index_world_snapshots_on_game_id_and_kind_and_turn"
    t.index ["game_id", "turn"], name: "index_world_snapshots_on_game_id_and_turn", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "blocks", "users", column: "blocked_id"
  add_foreign_key "blocks", "users", column: "blocker_id"
  add_foreign_key "commands", "countries"
  add_foreign_key "commands", "games"
  add_foreign_key "container_restarts", "games"
  add_foreign_key "countries", "games"
  add_foreign_key "countries", "users"
  add_foreign_key "forum_posts", "forum_threads", column: "thread_id"
  add_foreign_key "forum_posts", "users", column: "author_id"
  add_foreign_key "forum_threads", "forum_categories", column: "category_id"
  add_foreign_key "forum_threads", "users", column: "author_id"
  add_foreign_key "game_configs", "games"
  add_foreign_key "game_reservations", "games"
  add_foreign_key "game_reservations", "users"
  add_foreign_key "games", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "games", "users", column: "finished_by_id", on_delete: :nullify
  add_foreign_key "message_deliveries", "countries", column: "recipient_id"
  add_foreign_key "message_deliveries", "messages"
  add_foreign_key "messages", "countries", column: "sender_id"
  add_foreign_key "messages", "games"
  add_foreign_key "password_resets", "users"
  add_foreign_key "planned_capitals", "games"
  add_foreign_key "reports", "games"
  add_foreign_key "reports", "users", column: "reporter_id"
  add_foreign_key "scrollbacks", "countries"
  add_foreign_key "serious_matches", "games"
  add_foreign_key "sessions", "users"
  add_foreign_key "slices", "games"
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "users", "email_addresses"
  add_foreign_key "world_snapshots", "games"
end
