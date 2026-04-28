# frozen_string_literal: true

class CreateSolidQueueTables < ActiveRecord::Migration[8.0]
def change
create_table :solid_queue_processes do |t|
t.string :kind, null: false
t.datetime :last_heartbeat_at, null: false
t.bigint :supervisor_id
t.integer :pid, null: false
t.string :hostname
t.text :metadata

  t.timestamps  
end

add_index :solid_queue_processes, [:last_heartbeat_at]  
add_index :solid_queue_processes, [:supervisor_id]

create_table :solid_queue_jobs do |t|  
  t.string :queue_name, null: false  
  t.string :class_name, null: false  
  t.text :arguments  
  t.integer :priority, default: 0, null: false  
  t.string :active_job_id  
  t.datetime :scheduled_at  
  t.datetime :finished_at  
  t.string :concurrency_key

  t.timestamps  
end

add_index :solid_queue_jobs, [:queue_name, :finished_at]  
add_index :solid_queue_jobs, [:active_job_id]  
add_index :solid_queue_jobs, [:finished_at]  
add_index :solid_queue_jobs, :scheduled_at

create_table :solid_queue_scheduled_executions do |t|  
  t.references :job, null: false, index: { unique: true }  
  t.string :queue_name, null: false  
  t.integer :priority, default: 0, null: false  
  t.datetime :scheduled_at, null: false

  t.datetime :created_at, null: false  
end

add_index :solid_queue_scheduled_executions,  
          [:scheduled_at, :priority, :job_id],  
          name: "index_solid_queue_dispatch_all"

create_table :solid_queue_ready_executions do |t|  
  t.references :job, null: false, index: { unique: true }  
  t.string :queue_name, null: false  
  t.integer :priority, default: 0, null: false

  t.datetime :created_at, null: false  
end

add_index :solid_queue_ready_executions,  
          [:priority, :job_id],  
          name: "index_solid_queue_poll_all"  
add_index :solid_queue_ready_executions,  
          [:queue_name, :priority, :job_id],  
          name: "index_solid_queue_poll_by_queue"

create_table :solid_queue_claimed_executions do |t|  
  t.references :job, null: false, index: { unique: true }  
  t.bigint :process_id  
  t.datetime :created_at, null: false  
end

add_index :solid_queue_claimed_executions, [:process_id, :job_id]

create_table :solid_queue_blocked_executions do |t|  
  t.references :job, null: false, index: { unique: true }  
  t.string :queue_name, null: false  
  t.integer :priority, default: 0, null: false  
  t.string :concurrency_key, null: false  
  t.datetime :expires_at, null: false

  t.datetime :created_at, null: false  
end

add_index :solid_queue_blocked_executions,  
          [:concurrency_key, :priority, :job_id],  
          name: "index_solid_queue_blocked_by_concurrency"  
add_index :solid_queue_blocked_executions, [:expires_at, :concurrency_key],  
          name: "index_solid_queue_blocked_expiry"

create_table :solid_queue_failed_executions do |t|  
  t.references :job, null: false, index: { unique: true }  
  t.text :error

  t.datetime :created_at, null: false  
end

create_table :solid_queue_pauses do |t|  
  t.string :queue_name, null: false, index: { unique: true }  
  t.datetime :created_at, null: false  
end

create_table :solid_queue_semaphores do |t|  
  t.string :key, null: false, index: { unique: true }  
  t.integer :value, null: false, default: 1  
  t.datetime :expires_at, null: false

  t.timestamps  
end

add_index :solid_queue_semaphores, :expires_at  
add_index :solid_queue_semaphores, [:key, :value]

create_table :solid_queue_recurring_executions do |t|  
  t.references :job, null: false, index: { unique: true }  
  t.string :task_key, null: false  
  t.datetime :run_at, null: false

  t.datetime :created_at, null: false  
end

add_index :solid_queue_recurring_executions, [:task_key, :run_at], unique: true  
end
end

