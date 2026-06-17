ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Always start tests against the deterministic Fake backend with fresh state.
    setup do
      DockerClient.backend = :fake
      DockerClient::Fake.reset!
    end

    # Add more helper methods to be used by all tests here...
  end
end

module SignInHelper
  TEST_PASSWORD = "password123"

  def admin
    @admin ||= User.find_or_create_by!(email_address: "admin@kamal.test") { |u| u.password = TEST_PASSWORD }
  end

  def sign_in(user = admin)
    post session_path, params: { email_address: user.email_address, password: TEST_PASSWORD }
  end
end

class ActionDispatch::IntegrationTest
  include SignInHelper
end
