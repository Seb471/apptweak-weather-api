require "json"
require "date"
require_relative "database"
require_relative "validators/forecast_validator"

module ForecastStorage

  EXPECTED_TIMEPOINTS = (3..72).step(3).to_a.freeze
  
  def self.validate_forecast_init(forecast_init)
    return "forecast init must be a string" unless forecast_init.is_a?(String)

    begin
      DateTime.strptime(forecast_init, "%Y%m%d%H")
    rescue Date::Error
      return "forecast init must have a valid YYYYMMDDHH format"
    end

    nil
  end

  def self.create_retrieval(location_id, retrieved_at, forecast_init)
    DB.execute(
      "INSERT INTO retrievals (location_id, retrieved_at, forecast_init, status, received_count, valid_count, invalid_count) VALUES (?, ?, ?, ?, ?, ?, ?)",
      [location_id, retrieved_at, forecast_init, "incomplete", 0, 0, 0]
    )
    
    DB.last_insert_row_id
  end

  def self.record_failed_retrieval(location_id, retrieved_at)
    DB.execute(
      "INSERT INTO retrievals (location_id, retrieved_at, forecast_init, status, received_count, valid_count, invalid_count) VALUES (?, ?, ?, ?, ?, ?, ?)",
      [location_id, retrieved_at, nil, "failed", 0, 0, 0]
    )

    DB.last_insert_row_id
  end

  def self.store_entry(retrieval_id, entry, sequence_number)
    #Validation
    raw_data = JSON.generate(entry)

    validation_error = ForecastValidator.validate_entry(entry)
    status = validation_error ? "invalid" : "valid"
    
    temperature = nil
    timepoint = nil

    if entry.is_a?(Hash)
      temperature_error = ForecastValidator.validate_temperature(entry["temp2m"])
      timepoint_error = ForecastValidator.validate_timepoint(entry["timepoint"])

      temperature = entry["temp2m"] unless temperature_error
      timepoint = entry["timepoint"] unless timepoint_error
    end

    DB.execute(
      "INSERT INTO forecast_entries (retrieval_id, sequence_number, timepoint, temp2m, raw_data, status) VALUES (?, ?, ?, ?, ?, ?)",
      [retrieval_id, sequence_number, timepoint, temperature, raw_data, status]
    )

    status
  end

  def self.update_retrieval(retrieval_id, expected_count, received_count, valid_count, invalid_count, status)
    DB.execute(
      "UPDATE retrievals SET expected_count = ?, received_count = ?, valid_count = ?, invalid_count = ?, status = ? WHERE id = ?",
      [expected_count, received_count, valid_count, invalid_count, status, retrieval_id]
    )
  end

  def self.complete_forecast?(dataseries)
    return false unless dataseries.is_a?(Array)
    return false unless dataseries.length == EXPECTED_TIMEPOINTS.length

    timepoints = dataseries.map { |entry| entry["timepoint"] if entry.is_a?(Hash) }

    timepoints == EXPECTED_TIMEPOINTS
  end

  def self.store_forecast(location_id, retrieved_at, data)
    return "data must be a hash" unless data.is_a?(Hash)

    error = validate_forecast_init(data["init"])
    return error if error

    return "dataseries must be an array" unless data["dataseries"].is_a?(Array)

    dataseries = data["dataseries"]
    received_count = dataseries.length

    valid_count = 0
    invalid_count = 0
    retrieval_id = nil

    DB.transaction do
      retrieval_id = create_retrieval(location_id, retrieved_at, data["init"])

      dataseries.each_with_index do |entry, index|
        entry_status = store_entry(retrieval_id, entry, index + 1)

        if entry_status == "valid"
          valid_count += 1
        else
          invalid_count += 1
        end
      end

      if received_count.zero?
        status = "empty"
      elsif complete_forecast?(dataseries) && invalid_count.zero?
        status = "complete"
      else
        status = "incomplete"
      end

      update_retrieval(
        retrieval_id,
        EXPECTED_TIMEPOINTS.length,
        received_count,
        valid_count,
        invalid_count,
        status
      )
    end
    
    retrieval_id
  end

end