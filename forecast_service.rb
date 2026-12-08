require "time"
require "date"
require "tzinfo"
require_relative "weather_client"
require_relative "forecast_storage"

module ForecastService

  MAX_FORECAST_AGE = 12 * 60 * 60 #12 hours in seconds

  def self.latest_usable_retrieval(location_id)
    DB.execute(
      "SELECT id, retrieved_at FROM retrievals
      WHERE location_id = ? AND status = 'complete'
      ORDER BY retrieved_at DESC",
      [location_id]
    ).find do |retrieval|
      retrieved_at = Time.iso8601(retrieval[1])
      age = Time.now.utc - retrieved_at
      age >= 0 && age <= MAX_FORECAST_AGE
    end
  end

  def self.get_retrieval_entries(retrieval_id)
    DB.execute(
      "SELECT timepoint, temp2m FROM forecast_entries
      WHERE retrieval_id = ? AND status = 'valid'
      ORDER BY sequence_number ASC",
      [retrieval_id]
    )
  end

  def self.get_retrieval_context(retrieval_id)
    DB.execute(
      "SELECT retrievals.forecast_init, locations.timezone
      FROM retrievals
      JOIN locations ON locations.id = retrievals.location_id
      WHERE retrievals.id = ?",
      [retrieval_id]
    ).first
  end

  def self.group_entries_by_local_date(retrieval_id)
    forecast_init, timezone_name = get_retrieval_context(retrieval_id)

    init_time = DateTime.strptime(forecast_init, "%Y%m%d%H")
    timezone = TZInfo::Timezone.get(timezone_name)

    grouped = {}

    get_retrieval_entries(retrieval_id).each do |entry|
      timepoint, temperature = entry

      forecast_time = init_time + (timepoint / 24.0)
      local_date = timezone.to_local(forecast_time.to_time).to_date

      grouped[local_date] ||= []
      grouped[local_date] << [timepoint, temperature]
    end

    grouped
  end

  def self.expected_timepoints_for_local_date(forecast_init, timezone_name, date)
    init_time = DateTime.strptime(forecast_init, "%Y%m%d%H").to_time.utc
    timezone = TZInfo::Timezone.get(timezone_name)

    day_start = timezone.local_time(date.year, date.month, date.day).utc

    next_date = date + 1
    day_end = timezone.local_time(next_date.year, next_date.month, next_date.day).utc

    first_timepoint = (((day_start - init_time) / 10_800).ceil) * 3

    expected = []
    timepoint = first_timepoint

    while true
      forecast_time = init_time + (timepoint * 3600)
      break if forecast_time >= day_end

      expected << timepoint if forecast_time >= day_start
      timepoint += 3
    end

    expected
  end

  def self.complete_local_date?(forecast_init, timezone_name, date, entries)
    expected = expected_timepoints_for_local_date(
      forecast_init,
      timezone_name,
      date
    )

    received = entries.map { |entry| entry[0] }

    received.sort == expected.sort
  end

  def self.daily_temperature_summary(forecast_init, timezone_name, date, entries)
    entries ||= []

    unless complete_local_date?(forecast_init, timezone_name, date, entries)
      return {
        min: nil,
        max: nil,
        status: "unavailable"
      }
    end

    temperatures = entries.map { |entry| entry[1] }

    {
      min: temperatures.min,
      max: temperatures.max,
      status: "complete"
    }
  end

  def self.daily_forecast(retrieval_id, start_date, end_date)
    forecast_init, timezone_name = get_retrieval_context(retrieval_id)
    grouped = group_entries_by_local_date(retrieval_id)

    results = []

    (start_date..end_date).each do |date|
      summary = daily_temperature_summary(
        forecast_init,
        timezone_name,
        date,
        grouped[date]
      )

      result = {
        date: date.iso8601,
        "min-forecasted": summary[:min],
        "max-forecasted": summary[:max],
        status: summary[:status]
      }

      if summary[:status] == "unavailable"
        result[:reason] = "insufficient_forecast_coverage"
      end

      results << result
    end

    results
  end

  def self.retrieve_all_forecasts
    results = []

    DB.execute("SELECT slug FROM locations").each do |location|
      slug = location[0]

      begin
        retrieval_id = retrieve_forecast(slug)

        if retrieval_id
          status = DB.execute(
            "SELECT status FROM retrievals WHERE id = ?",
            [retrieval_id]
          ).first[0]

          results << [slug, status, nil]
        else
          results << [slug, "failed", "Location not found"]
        end
      rescue StandardError => error
        results << [slug, "failed", error.message]
      end
    end

    failure_count = results.count { |result| result[1] != "complete" }

    puts "#{results.length} locations processed, #{failure_count} failures"

    results.each do |slug, status, message|
      if status == "complete"
        puts "\t#{slug}: processed successfully"
      else
        puts "\t#{slug}: failed — #{message || "retrieval status: #{status}"}"
      end
    end
  end

  def self.retrieve_forecast(slug)

    location = DB.execute(
      "SELECT id, latitude, longitude FROM locations WHERE slug = ?",
      [slug]
    ).first

    return nil unless location
    
    timestamp = Time.now.utc.iso8601

    begin
      data = WeatherClient.fetch_forecast(location[1], location[2])
      ForecastStorage.store_forecast(location[0], timestamp, data)
    rescue WeatherClient::Error
      ForecastStorage.record_failed_retrieval(location[0], timestamp)
    end
	
  end

end