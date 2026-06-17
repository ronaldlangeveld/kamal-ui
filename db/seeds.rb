# frozen_string_literal: true

# Bootstrap the single admin from the environment. Idempotent.
#   ADMIN_EMAIL / ADMIN_PASSWORD
email    = ENV["ADMIN_EMAIL"].presence
password = ENV["ADMIN_PASSWORD"].presence

if email && password
  user = User.find_or_initialize_by(email_address: email.strip.downcase)
  user.password = password
  user.save!
  puts "Admin ready: #{user.email_address}"
elsif User.none?
  warn "No admin user. Set ADMIN_EMAIL and ADMIN_PASSWORD, then run bin/rails db:seed " \
       "or bin/rails kamal_ui:setup."
end
