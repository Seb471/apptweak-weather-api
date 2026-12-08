require_relative "test_helper"

class AppTest < Minitest::Test
	include Rack::Test::Methods
	include TestSupport

	def app
		Sinatra::Application
	end

	def setup
		DB.execute("DELETE FROM forecast_entries")
		DB.execute("DELETE FROM retrievals")
		DB.execute("DELETE FROM locations")
	end

	def test_create_location_returns_201
		post "/locations",
			{
				slug: "brussels",
				latitude: 50.85,
				longitude: 4.35,
				timezone: "Europe/Brussels"
			}.to_json,
			{ "CONTENT_TYPE" => "application/json" }

		assert_equal 201, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "brussels", response["slug"]
		assert_equal 50.85, response["latitude"]
		assert_equal 4.35, response["longitude"]
		assert_equal "Europe/Brussels", response["timezone"]
	end

	def test_create_location_persists_location_in_database
		post "/locations",
			{
				slug: "brussels",
				latitude: 50.85,
				longitude: 4.35,
				timezone: "Europe/Brussels"
			}.to_json,
			{ "CONTENT_TYPE" => "application/json" }

		location = DB.execute(
			"SELECT slug, latitude, longitude, timezone FROM locations WHERE slug = ?",
			["brussels"]
		).first

		assert_equal ["brussels", 50.85, 4.35, "Europe/Brussels"], location
	end

	def test_create_location_returns_409_for_duplicate_slug
		post "/locations",
			{
				slug: "brussels",
				latitude: 50.85,
				longitude: 4.35,
				timezone: "Europe/Brussels"
			}.to_json,
			{ "CONTENT_TYPE" => "application/json" }

		post "/locations",
			{
				slug: "brussels",
				latitude: 51.05,
				longitude: 3.72,
				timezone: "Europe/Brussels"
			}.to_json,
			{ "CONTENT_TYPE" => "application/json" }

		assert_equal 409, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Database constraint violation", response["error"]
	end

	def test_create_location_returns_400_for_invalid_json
		post "/locations",
			"{ invalid json",
			{ "CONTENT_TYPE" => "application/json" }

		assert_equal 400, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Invalid JSON", response["error"]
		assert response["details"]
	end

	def test_create_location_returns_400_for_missing_fields
		post "/locations",
			{
				slug: "brussels",
				latitude: 50.85,
				longitude: 4.35
			}.to_json,
			{ "CONTENT_TYPE" => "application/json" }

		assert_equal 400, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Invalid location", response["error"]
	end

	def test_create_location_does_not_persist_invalid_location
		post "/locations",
			{
				slug: "brussels",
				latitude: 50.85,
				longitude: 4.35
			}.to_json,
			{ "CONTENT_TYPE" => "application/json" }

		location = DB.execute(
			"SELECT id FROM locations WHERE slug = ?",
			["brussels"]
		).first

		assert_equal 400, last_response.status
		assert_nil location
	end

	def test_get_forecast_returns_404_for_unknown_location
		get "/forecast",
			{
				slug: "unknown-location",
				start_date: "2026-12-08",
				end_date: "2026-12-09"
			}

		assert_equal 404, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Not found", response["error"]
	end

	def test_get_forecast_returns_400_for_invalid_date_format
		get "/forecast",
			{
				slug: "brussels",
				start_date: "08-12-2026",
				end_date: "2026-12-09"
			}

		assert_equal 400, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Invalid forecast", response["error"]
	end

	def test_get_forecast_returns_400_for_impossible_calendar_date
		get "/forecast",
			{
				slug: "brussels",
				start_date: "2026-02-30",
				end_date: "2026-03-01"
			}

		assert_equal 400, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Invalid forecast", response["error"]
	end

	def test_get_forecast_returns_400_when_start_date_is_missing
		get "/forecast",
			{
				slug: "brussels",
				end_date: "2026-12-09"
			}

		assert_equal 400, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Invalid forecast", response["error"]
	end

	def test_get_forecast_returns_400_when_end_date_is_missing
		get "/forecast",
			{
				slug: "brussels",
				start_date: "2026-12-08"
			}

		assert_equal 400, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Invalid forecast", response["error"]
	end

	def test_get_forecast_returns_400_when_start_date_is_after_end_date
		get "/forecast",
			{
				slug: "brussels",
				start_date: "2026-12-10",
				end_date: "2026-12-08"
			}

		assert_equal 400, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Invalid forecast", response["error"]
	end

	def test_get_forecast_returns_503_when_no_usable_retrieval_exists
		create_test_location

		get "/forecast",
			{
				slug: "test-location",
				start_date: "2026-12-08",
				end_date: "2026-12-09"
			}

		assert_equal 503, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Forecast unavailable", response["error"]
	end

	def test_get_forecast_returns_200_with_complete_forecast
		location_id = create_test_location

		data = {
			"init" => "2026120718",
			"dataseries" => ForecastStorage::EXPECTED_TIMEPOINTS.map do |timepoint|
				{
					"timepoint" => timepoint,
					"temp2m" => timepoint
				}
			end
		}

		ForecastStorage.store_forecast(
			location_id,
			Time.now.utc.iso8601,
			data
		)

		get "/forecast",
			{
				slug: "test-location",
				start_date: "2026-12-08",
				end_date: "2026-12-08"
			}

		assert_equal 200, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal 1, response.length
		assert_equal "2026-12-08", response[0]["date"]
		assert_equal 6.0, response[0]["min-forecasted"]
		assert_equal 27.0, response[0]["max-forecasted"]
		assert_equal "complete", response[0]["status"]
	end

	def test_get_forecast_returns_unavailable_for_date_without_coverage
		location_id = create_test_location

		data = {
			"init" => "2026120718",
			"dataseries" => ForecastStorage::EXPECTED_TIMEPOINTS.map do |timepoint|
				{
					"timepoint" => timepoint,
					"temp2m" => timepoint
				}
			end
		}

		ForecastStorage.store_forecast(
			location_id,
			Time.now.utc.iso8601,
			data
		)

		get "/forecast",
			{
				slug: "test-location",
				start_date: "2026-12-10",
				end_date: "2026-12-10"
			}

		assert_equal 200, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal 1, response.length
		assert_equal "2026-12-10", response[0]["date"]
		assert_nil response[0]["min-forecasted"]
		assert_nil response[0]["max-forecasted"]
		assert_equal "unavailable", response[0]["status"]
		assert_equal "insufficient_forecast_coverage", response[0]["reason"]
	end

	def test_get_forecast_uses_older_complete_retrieval_when_newer_is_incomplete
		location_id = create_test_location

		data = {
			"init" => "2026120718",
			"dataseries" => ForecastStorage::EXPECTED_TIMEPOINTS.map do |timepoint|
				{
					"timepoint" => timepoint,
					"temp2m" => timepoint
				}
			end
		}

		# Store an older complete retrieval
		ForecastStorage.store_forecast(
			location_id,
			(Time.now.utc - 3600).iso8601,
			data
		)

		# Store a newer incomplete retrieval
		incomplete_data = data.merge(
			"dataseries" => data["dataseries"].first(2)
		)

		ForecastStorage.store_forecast(
			location_id,
			Time.now.utc.iso8601,
			incomplete_data
		)

		get "/forecast",
			{
				slug: "test-location",
				start_date: "2026-12-08",
				end_date: "2026-12-08"
			}

		assert_equal 200, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal 6.0, response[0]["min-forecasted"]
		assert_equal 27.0, response[0]["max-forecasted"]
		assert_equal "complete", response[0]["status"]
	end

	def test_get_forecast_returns_503_when_only_retrieval_is_stale
		location_id = create_test_location

		data = {
			"init" => "2026120718",
			"dataseries" => ForecastStorage::EXPECTED_TIMEPOINTS.map do |timepoint|
				{
					"timepoint" => timepoint,
					"temp2m" => timepoint
				}
			end
		}

		stale_timestamp = Time.now.utc - ForecastService::MAX_FORECAST_AGE - 3600

		ForecastStorage.store_forecast(
			location_id,
			stale_timestamp.iso8601,
			data
		)

		get "/forecast",
			{
				slug: "test-location",
				start_date: "2026-12-08",
				end_date: "2026-12-08"
			}

		assert_equal 503, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Forecast unavailable", response["error"]
	end

	def test_get_forecast_returns_400_for_invalid_slug
		get "/forecast",
			{
				slug: "Invalid Slug!",
				start_date: "2026-12-08",
				end_date: "2026-12-09"
			}

		assert_equal 400, last_response.status

		response = JSON.parse(last_response.body)

		assert_equal "Invalid forecast", response["error"]
	end

end