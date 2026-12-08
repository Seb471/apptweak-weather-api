require "tzinfo"

module LocationValidator
	
  def self.validate_slug(slug)
    return "slug must be a string" unless slug.is_a?(String)
    return "slug must contain only lowercase letters, numbers and single hyphens, and cannot start or end with a hyphen" unless /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/.match?(slug)

    nil
  end

  def self.validate_latitude(latitude)
    return "latitude must be a number" unless latitude.is_a?(Numeric)
    return "latitude must be between -90 and 90" unless (-90..90).include?(latitude)

    nil
  end

  def self.validate_longitude(longitude)
    return "longitude must be a number" unless longitude.is_a?(Numeric)
    return "longitude must be between -180 and 180" unless (-180..180).include?(longitude)

    nil
  end

  def self.validate_timezone(timezone)
    return "timezone must be a string" unless timezone.is_a?(String)

    begin
      TZInfo::Timezone.get(timezone)
    rescue TZInfo::InvalidTimezoneIdentifier
      return "timezone must be a valid IANA timezone identifier"
    end

    nil
  end

  def self.validate_location(location)
    return "Request body must be a JSON object" unless location.is_a?(Hash)
    return "Missing required fields" unless location.key?("slug") && location.key?("latitude") && location.key?("longitude") && location.key?("timezone")

    error = validate_slug(location["slug"])
    return error if error

    error = validate_latitude(location["latitude"])
    return error if error

    error = validate_longitude(location["longitude"])
    return error if error

    error = validate_timezone(location["timezone"])
    return error if error

    nil
  end

end