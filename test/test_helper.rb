ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

class ActiveSupport::TestCase
  # Run tests in parallel with specified workers
  parallelize(workers: :number_of_processors)

  # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
  fixtures :all

  def stub_spotify_api(**methods)
    originals = methods.keys.to_h { |name| [name, SpotifyApi.method(name)] }
    methods.each { |name, implementation| SpotifyApi.define_singleton_method(name, &implementation) }
    yield
  ensure
    originals&.each { |name, implementation| SpotifyApi.define_singleton_method(name, implementation) }
  end
end

class ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
end
