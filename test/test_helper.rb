ENV["APP_ENV"] = "test"

require "minitest/autorun"
require "rack/test"
require_relative "../app"
require_relative "support"