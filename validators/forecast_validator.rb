require "date"
require_relative "location_validator"

module ForecastValidator
  
  def self.validate_date(date, field_name)
    return "#{field_name} must be a string" unless date.is_a?(String)
    return "#{field_name} must have a YYYY-MM-DD format" unless /\A\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])\z/.match?(date)
    begin
      Date.iso8601(date)
    rescue Date::Error
      return "#{field_name} is not a valid date"
    end
    nil
  end

  def self.validate_temperature(temperature)
    return "temperature must be a number" unless temperature.is_a?(Numeric)
    return "temperature must be a finite number" if temperature.is_a?(Float) && !temperature.finite?

    nil
  end

  def self.validate_timepoint(timepoint)
    return "timepoint must be an integer" unless timepoint.is_a?(Integer)
    return "timepoint must be strictly positive" unless timepoint > 0

    nil
  end

  def self.validate_entry(entry)
    return "entry must be a hash" unless entry.is_a?(Hash)
    return "entry is missing required fields" unless entry.key?("timepoint") && entry.key?("temp2m")

    error = validate_timepoint(entry["timepoint"])
    return error if error

    error = validate_temperature(entry["temp2m"])
    return error if error

    nil
  end

  def self.validate_forecast(params)
    error = LocationValidator.validate_slug(params["slug"])
    return error if error
    error = validate_date(params["start_date"], "start_date")
    return error if error
    error = validate_date(params["end_date"], "end_date")
    return error if error
    return "start_date must be before or equal to end_date" unless Date.iso8601(params["start_date"]) <= Date.iso8601(params["end_date"])
    nil
  end

end