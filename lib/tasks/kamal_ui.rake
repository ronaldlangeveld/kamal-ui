# frozen_string_literal: true

namespace :kamal_ui do
  desc "Create or update the single admin user from ADMIN_EMAIL / ADMIN_PASSWORD"
  task setup: :environment do
    email    = ENV["ADMIN_EMAIL"].presence
    password = ENV["ADMIN_PASSWORD"].presence

    abort "Set ADMIN_EMAIL and ADMIN_PASSWORD." unless email && password

    user = User.find_or_initialize_by(email_address: email.strip.downcase)
    user.password = password
    user.save!
    puts "Admin ready: #{user.email_address}"
  end
end
