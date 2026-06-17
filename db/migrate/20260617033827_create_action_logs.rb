# frozen_string_literal: true

class CreateActionLogs < ActiveRecord::Migration[8.1]
  def change
    create_table :action_logs do |t|
      t.string :actor,  null: false
      t.string :action, null: false
      t.string :target, null: false
      t.string :result, null: false, default: "pending"
      t.string :detail

      t.timestamps
    end

    add_index :action_logs, :created_at
  end
end
