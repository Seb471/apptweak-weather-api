require_relative "test_helper"

class ForecastServiceTest < Minitest::Test
  include TestSupport

	def setup
		DB.execute("DELETE FROM forecast_entries")
		DB.execute("DELETE FROM retrievals")
		DB.execute("DELETE FROM locations")
	end

	def test_latest_usable_retrieval_returns_recent_complete_retrieval
		location_id = create_test_location
		retrieved_at = Time.now.utc.iso8601

		DB.execute(
			"INSERT INTO retrievals (location_id, retrieved_at, forecast_init, status, received_count, valid_count, invalid_count)
			VALUES (?, ?, ?, ?, ?, ?, ?)",
			[location_id, retrieved_at, "2026120812", "complete", 24, 24, 0]
		)

		retrieval_id = DB.last_insert_row_id

		result = ForecastService.latest_usable_retrieval(location_id)

		assert_equal retrieval_id, result[0]
	end

	def test_latest_usable_retrieval_ignores_newer_incomplete_retrieval
		location_id = create_test_location

		DB.execute(
			"INSERT INTO retrievals (location_id, retrieved_at, forecast_init, status, received_count, valid_count, invalid_count)
			VALUES (?, ?, ?, ?, ?, ?, ?)",
			[location_id, (Time.now.utc - 3600).iso8601, "2026120812", "complete", 24, 24, 0]
		)

		complete_id = DB.last_insert_row_id

		DB.execute(
			"INSERT INTO retrievals (location_id, retrieved_at, forecast_init, status, received_count, valid_count, invalid_count)
			VALUES (?, ?, ?, ?, ?, ?, ?)",
			[location_id, Time.now.utc.iso8601, "2026120812", "incomplete", 23, 23, 0]
		)

		result = ForecastService.latest_usable_retrieval(location_id)

		assert_equal complete_id, result[0]
	end

	def test_latest_usable_retrieval_ignores_stale_retrieval
		location_id = create_test_location

		DB.execute(
			"INSERT INTO retrievals (location_id, retrieved_at, forecast_init, status, received_count, valid_count, invalid_count)
			VALUES (?, ?, ?, ?, ?, ?, ?)",
			[location_id, (Time.now.utc - ForecastService::MAX_FORECAST_AGE - 3600).iso8601, "2026120812", "complete", 24, 24, 0]
		)

		result = ForecastService.latest_usable_retrieval(location_id)

		assert_nil result
	end

	def test_latest_usable_retrieval_ignores_future_retrieval
		location_id = create_test_location

		DB.execute(
			"INSERT INTO retrievals (location_id, retrieved_at, forecast_init, status, received_count, valid_count, invalid_count)
			VALUES (?, ?, ?, ?, ?, ?, ?)",
			[location_id, (Time.now.utc + 3600).iso8601, "2026120812", "complete", 24, 24, 0]
		)

		result = ForecastService.latest_usable_retrieval(location_id)

		assert_nil result
	end

	def test_latest_usable_retrieval_returns_retrieval_just_within_freshness_limit
		location_id = create_test_location

		DB.execute(
			"INSERT INTO retrievals (location_id, retrieved_at, forecast_init, status, received_count, valid_count, invalid_count)
			VALUES (?, ?, ?, ?, ?, ?, ?)",
			[location_id, (Time.now.utc - ForecastService::MAX_FORECAST_AGE + 60).iso8601, "2026120812", "complete", 24, 24, 0]
		)

		retrieval_id = DB.last_insert_row_id

		result = ForecastService.latest_usable_retrieval(location_id)

		assert_equal retrieval_id, result[0]
	end

	def test_group_entries_by_local_date
		location_id = create_test_location

		retrieval_id = ForecastStorage.store_forecast(
			location_id,
			"2026-12-08T12:00:00Z",
			{
				"init" => "2026120718",
				"dataseries" => ForecastStorage::EXPECTED_TIMEPOINTS.map do |timepoint|
					{
						"timepoint" => timepoint,
						"temp2m" => 10
					}
				end
			}
		)

		result = ForecastService.group_entries_by_local_date(retrieval_id)

		assert_equal [3], result[Date.new(2026, 12, 7)].map { |entry| entry[0] }
		assert_equal (6..27).step(3).to_a, result[Date.new(2026, 12, 8)].map { |entry| entry[0] }
	end

	def test_complete_local_date_returns_true_for_full_day
		date = Date.new(2026, 12, 8)
		forecast_init = "2026120718"
		timezone = "Europe/Brussels"

		entries = (6..27).step(3).map do |timepoint|
			[timepoint, 10.0]
		end

		result = ForecastService.complete_local_date?(
			forecast_init,
			timezone,
			date,
			entries
		)

		assert result
	end

	def test_complete_local_date_returns_false_when_timepoint_is_missing
		date = Date.new(2026, 12, 8)
		forecast_init = "2026120718"
		timezone = "Europe/Brussels"

		entries = (6..27).step(3).map do |timepoint|
			[timepoint, 10.0]
		end

		entries.pop

		result = ForecastService.complete_local_date?(
			forecast_init,
			timezone,
			date,
			entries
		)

		refute result
	end

	def test_daily_temperature_summary_returns_min_and_max_for_complete_day
		date = Date.new(2026, 12, 8)
		forecast_init = "2026120718"
		timezone = "Europe/Brussels"

		entries = (6..27).step(3).map.with_index do |timepoint, index|
			[timepoint, index * 2.0 + 1]
		end

		result = ForecastService.daily_temperature_summary(
			forecast_init,
			timezone,
			date,
			entries
		)

		assert_equal 1.0, result[:min]
		assert_equal 15.0, result[:max]
		assert_equal "complete", result[:status]
	end

	def test_daily_temperature_summary_returns_unavailable_for_incomplete_day
		date = Date.new(2026, 12, 8)
		forecast_init = "2026120718"
		timezone = "Europe/Brussels"

		entries = (6..27).step(3).map do |timepoint|
			[timepoint, 10.0]
		end

		entries.pop

		result = ForecastService.daily_temperature_summary(
			forecast_init,
			timezone,
			date,
			entries
		)

		assert_nil result[:"min-forecasted"]
		assert_nil result[:"max-forecasted"]
		assert_equal "unavailable", result[:status]
	end

	def test_daily_forecast_returns_complete_daily_forecast
		location_id = create_test_location

		retrieval_id = ForecastStorage.store_forecast(
			location_id,
			"2026-12-08T12:00:00Z",
			{
				"init" => "2026120718",
				"dataseries" => (3..72).step(3).map do |timepoint|
					{
						"timepoint" => timepoint,
						"temp2m" => timepoint.to_f
					}
				end
			}
		)

		result = ForecastService.daily_forecast(
			retrieval_id,
			Date.new(2026, 12, 8),
			Date.new(2026, 12, 8)
		)

		assert_equal 1, result.length
		assert_equal "2026-12-08", result[0][:date]
		assert_equal 6.0, result[0][:"min-forecasted"]
		assert_equal 27.0, result[0][:"max-forecasted"]
		assert_equal "complete", result[0][:status]
	end

	def test_daily_forecast_returns_all_dates_including_unavailable_dates
		location_id = create_test_location

		retrieval_id = ForecastStorage.store_forecast(
			location_id,
			"2026-12-08T12:00:00Z",
			{
				"init" => "2026120718",
				"dataseries" => ForecastStorage::EXPECTED_TIMEPOINTS.map do |timepoint|
					{
						"timepoint" => timepoint,
						"temp2m" => timepoint.to_f
					}
				end
			}
		)

		result = ForecastService.daily_forecast(
			retrieval_id,
			Date.new(2026, 12, 7),
			Date.new(2026, 12, 10)
		)

		assert_equal 4, result.length

		assert_equal "unavailable", result[0][:status]
		assert_equal "insufficient_forecast_coverage", result[0][:reason]

		assert_equal "complete", result[1][:status]
		assert_equal "complete", result[2][:status]

		assert_equal "unavailable", result[3][:status]
		assert_equal "insufficient_forecast_coverage", result[3][:reason]
	end

	def test_expected_timepoints_for_spring_dst_transition
		result = ForecastService.expected_timepoints_for_local_date(
			"2026032818",
			"Europe/Brussels",
			Date.new(2026, 3, 29)
		)

		assert_equal (6..27).step(3).to_a, result
	end

	def test_expected_timepoints_for_autumn_dst_transition
		result = ForecastService.expected_timepoints_for_local_date(
			"2026102418",
			"Europe/Brussels",
			Date.new(2026, 10, 25)
		)

		assert_equal (6..27).step(3).to_a, result
	end

	def test_daily_forecast_marks_incomplete_day_as_unavailable
		location_id = create_test_location

		retrieval_id = ForecastStorage.store_forecast(
			location_id,
			"2026-12-08T12:00:00Z",
			{
				"init" => "2026120718",
				"dataseries" => ForecastStorage::EXPECTED_TIMEPOINTS.map do |timepoint|
					{
						"timepoint" => timepoint,
						"temp2m" => timepoint.to_f
					}
				end
			}
		)

		result = ForecastService.daily_forecast(
			retrieval_id,
			Date.new(2026, 12, 7),
			Date.new(2026, 12, 7)
		)

		assert_equal 1, result.length
		assert_nil result[0][:"min-forecasted"]
		assert_nil result[0][:"max-forecasted"]
		assert_equal "unavailable", result[0][:status]
		assert_equal "insufficient_forecast_coverage", result[0][:reason]
	end

	def test_latest_usable_retrieval_returns_nil_when_no_retrieval_exists
		location_id = create_test_location

		result = ForecastService.latest_usable_retrieval(location_id)

		assert_nil result
	end

	def test_latest_usable_retrieval_returns_newest_complete_retrieval
		location_id = create_test_location

		DB.execute(
			"INSERT INTO retrievals (location_id, retrieved_at, forecast_init, status, received_count, valid_count, invalid_count)
			VALUES (?, ?, ?, ?, ?, ?, ?)",
			[location_id, (Time.now.utc - 3600).iso8601, "2026120812", "complete", 24, 24, 0]
		)

		older_id = DB.last_insert_row_id

		DB.execute(
			"INSERT INTO retrievals (location_id, retrieved_at, forecast_init, status, received_count, valid_count, invalid_count)
			VALUES (?, ?, ?, ?, ?, ?, ?)",
			[location_id, Time.now.utc.iso8601, "2026120818", "complete", 24, 24, 0]
		)

		newer_id = DB.last_insert_row_id

		result = ForecastService.latest_usable_retrieval(location_id)

		assert_equal newer_id, result[0]
		refute_equal older_id, result[0]
	end

end