# frozen_string_literal: true

require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "authenticates with the correct password" do
    user = User.create!(email_address: "owner@example.com", password: "s3cret-pass")
    assert user.authenticate("s3cret-pass")
    assert_not user.authenticate("wrong")
  end

  test "normalizes email to lowercase and strips whitespace" do
    user = User.create!(email_address: "  Owner@Example.com ", password: "s3cret-pass")
    assert_equal "owner@example.com", user.email_address
  end

  test "requires a unique email" do
    User.create!(email_address: "dup@example.com", password: "s3cret-pass")
    dup = User.new(email_address: "dup@example.com", password: "another")
    assert_not dup.valid?
  end

  test "requires a password" do
    user = User.new(email_address: "nopass@example.com")
    assert_not user.valid?
  end
end
