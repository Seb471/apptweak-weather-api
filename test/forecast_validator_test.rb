require_relative "test_helper"

class ForecastValidatorTest < Minitest::Test
  
  def test_valid_date
    result = ForecastValidator.validate_date("2026-12-08", "start_date")

    assert_nil result
  end

  def test_invalid_date_format
    result = ForecastValidator.validate_date("08-12-2026", "start_date")

    assert_equal "start_date must have a YYYY-MM-DD format", result
  end

  def test_invalid_date
    result = ForecastValidator.validate_date("2026-02-30", "start_date")

    assert_equal "start_date is not a valid date", result
  end

  def test_valid_temperature
    result = ForecastValidator.validate_temperature(12.5)

    assert_nil result
  end

  def test_invalid_temperature_type
    result = ForecastValidator.validate_temperature("12.5")

    assert_equal "temperature must be a number", result
  end

  def test_invalid_temperature_nan
    result = ForecastValidator.validate_temperature(Float::NAN)

    assert_equal "temperature must be a finite number", result
  end

  def test_invalid_temperature_infinity
    result = ForecastValidator.validate_temperature(Float::INFINITY)

    assert_equal "temperature must be a finite number", result
  end

  def test_valid_timepoint
    result = ForecastValidator.validate_timepoint(3)

    assert_nil result
  end

  def test_invalid_timepoint_type
    result = ForecastValidator.validate_timepoint(3.5)

    assert_equal "timepoint must be an integer", result
  end

  def test_invalid_timepoint_zero
    result = ForecastValidator.validate_timepoint(0)

    assert_equal "timepoint must be strictly positive", result
  end

  def test_invalid_timepoint_negative
    result = ForecastValidator.validate_timepoint(-3)

    assert_equal "timepoint must be strictly positive", result
  end

  def test_valid_entry
    entry = {
      "timepoint" => 3,
      "temp2m" => 12
    }

    result = ForecastValidator.validate_entry(entry)

    assert_nil result
  end

  def test_invalid_entry_type
    result = ForecastValidator.validate_entry("not an entry")

    assert_equal "entry must be a hash", result
  end

  def test_invalid_entry_missing_required_field
    entry = {
      "timepoint" => 3
    }

    result = ForecastValidator.validate_entry(entry)

    assert_equal "entry is missing required fields", result
  end

  def test_invalid_entry_timepoint
    entry = {
      "timepoint" => 0,
      "temp2m" => 12
    }

    result = ForecastValidator.validate_entry(entry)

    assert_equal "timepoint must be strictly positive", result
  end

  def test_invalid_entry_temperature
    entry = {
      "timepoint" => 3,
      "temp2m" => "12"
    }

    result = ForecastValidator.validate_entry(entry)

    assert_equal "temperature must be a number", result
  end

  def test_valid_forecast
    params = {
      "slug" => "brussels",
      "start_date" => "2026-12-08",
      "end_date" => "2026-12-10"
    }

    result = ForecastValidator.validate_forecast(params)

    assert_nil result
  end

  def test_valid_forecast_same_start_and_end_date
    params = {
      "slug" => "brussels",
      "start_date" => "2026-12-08",
      "end_date" => "2026-12-08"
    }

    result = ForecastValidator.validate_forecast(params)

    assert_nil result
  end

  def test_invalid_forecast_slug
    params = {
      "slug" => "Brussels",
      "start_date" => "2026-12-08",
      "end_date" => "2026-12-10"
    }

    result = ForecastValidator.validate_forecast(params)

    assert_equal "slug must contain only lowercase letters, numbers and single hyphens, and cannot start or end with a hyphen", result
  end

  def test_invalid_forecast_date_order
    params = {
      "slug" => "brussels",
      "start_date" => "2026-12-10",
      "end_date" => "2026-12-08"
    }

    result = ForecastValidator.validate_forecast(params)

    assert_equal "start_date must be before or equal to end_date", result
  end

end