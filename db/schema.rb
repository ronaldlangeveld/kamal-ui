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

ActiveRecord::Schema[8.1].define(version: 2026_06_18_090000) do
  create_table "action_logs", force: :cascade do |t|
    t.string "action", null: false
    t.string "actor", null: false
    t.datetime "created_at", null: false
    t.string "detail"
    t.string "result", default: "pending", null: false
    t.string "target", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_action_logs_on_created_at"
  end

  create_table "metric_samples", force: :cascade do |t|
    t.string "container_id", null: false
    t.float "cpu_pct"
    t.bigint "mem_bytes"
    t.bigint "mem_limit"
    t.datetime "recorded_at", null: false
    t.string "role"
    t.string "service", null: false
    t.string "short_name"
    t.index ["container_id", "recorded_at"], name: "index_metric_samples_on_container_id_and_recorded_at"
    t.index ["recorded_at"], name: "index_metric_samples_on_recorded_at"
    t.index ["service", "recorded_at"], name: "index_metric_samples_on_service_and_recorded_at"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
  end
end
