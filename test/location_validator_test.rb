require_relative "test_helper"

class LocationValidatorTest < Minitest::Test

	def test_valid_slug
		result = LocationValidator.validate_slug("brussels")

		assert_nil result
	end

  def test_invalid_slug_capital_letter
    result = LocationValidator.validate_slug("Brussels")

    assert_equal "slug must contain only lowercase letters, numbers and single hyphens, and cannot start or end with a hyphen", result
  end

  def test_invalid_slug_leading_hyphen
    result = LocationValidator.validate_slug("-brussels")

    assert_equal "slug must contain only lowercase letters, numbers and single hyphens, and cannot start or end with a hyphen", result
  end  
  
  def test_invalid_slug_trailing_hyphen
    result = LocationValidator.validate_slug("brussels-")

    assert_equal "slug must contain only lowercase letters, numbers and single hyphens, and cannot start or end with a hyphen", result
  end
  
  def test_invalid_slug_consecutive_hyphen
    result = LocationValidator.validate_slug("brussels--city")

    assert_equal "slug must contain only lowercase letters, numbers and single hyphens, and cannot start or end with a hyphen", result
  end

  def test_valid_latitude
    result = LocationValidator.validate_latitude(0)

    assert_nil result
  end

  def test_valid_latitude_upper_boundary
    result = LocationValidator.validate_latitude(90)

    assert_nil result
  end

  def test_valid_latitude_lower_boundary
    result = LocationValidator.validate_latitude(-90)

    assert_nil result
  end

  def test_invalid_latitude_type
    result = LocationValidator.validate_latitude("0")

    assert_equal "latitude must be a number", result
  end

  def test_invalid_latitude_outside_range
    result = LocationValidator.validate_latitude(180)

    assert_equal "latitude must be between -90 and 90", result
  end

  def test_valid_longitude
    result = LocationValidator.validate_longitude(0)

    assert_nil result
  end

  def test_valid_longitude_upper_boundary
    result = LocationValidator.validate_longitude(180)

    assert_nil result
  end

  def test_valid_longitude_lower_boundary
    result = LocationValidator.validate_longitude(-180)

    assert_nil result
  end

  def test_invalid_longitude_type
    result = LocationValidator.validate_longitude("0")

    assert_equal "longitude must be a number", result
  end

  def test_invalid_longitude_outside_range
    result = LocationValidator.validate_longitude(181)

    assert_equal "longitude must be between -180 and 180", result
  end

  def test_valid_timezone
    result = LocationValidator.validate_timezone("Europe/Brussels")

    assert_nil result
  end

  def test_invalid_timezone_type
    result = LocationValidator.validate_timezone(123)

    assert_equal "timezone must be a string", result
  end

  def test_invalid_timezone
    result = LocationValidator.validate_timezone("Not/A_Timezone")

    assert_equal "timezone must be a valid IANA timezone identifier", result
  end

  def test_valid_location
    location = {
      "slug" => "brussels",
      "latitude" => 50.8503,
      "longitude" => 4.3517,
      "timezone" => "Europe/Brussels"
    }

    result = LocationValidator.validate_location(location)

    assert_nil result
  end

  def test_invalid_location_type
    result = LocationValidator.validate_location("brussels")

    assert_equal "Request body must be a JSON object", result
  end

  def test_invalid_location_missing_timezone
    location = {
      "slug" => "brussels",
      "latitude" => 50.8503,
      "longitude" => 4.3517
    }

    result = LocationValidator.validate_location(location)

    assert_equal "Missing required fields", result
  end

  def test_invalid_location_slug
    location = {
      "slug" => "Brussels",
      "latitude" => 50.8503,
      "longitude" => 4.3517,
      "timezone" => "Europe/Brussels"
    }

    result = LocationValidator.validate_location(location)

    assert_equal "slug must contain only lowercase letters, numbers and single hyphens, and cannot start or end with a hyphen", result
  end

end