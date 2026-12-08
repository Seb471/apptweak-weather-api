require_relative "test_helper"

class ForecastStorageTest < Minitest::Test
  include TestSupport

	def setup
		DB.execute("DELETE FROM forecast_entries")
		DB.execute("DELETE FROM retrievals")
		DB.execute("DELETE FROM locations")
	end

	def valid_forecast_data
		{
			"init" => "2026120812",
			"dataseries" => ForecastStorage::EXPECTED_TIMEPOINTS.map do |timepoint|
				{
					"timepoint" => timepoint,
					"temp2m" => 10
				}
			end
		}
	end

	def test_valid_forecast_init
		result = ForecastStorage.validate_forecast_init("2026120812")

		assert_nil result
	end

	def test_invalid_forecast_init_format
		result = ForecastStorage.validate_forecast_init("2026-12-08 12:00")

		assert_equal "forecast init must have a valid YYYYMMDDHH format", result
	end

	def test_invalid_forecast_init_date
		result = ForecastStorage.validate_forecast_init("2026130812")

		assert_equal "forecast init must have a valid YYYYMMDDHH format", result
	end

	def test_forecast_init_wrong_type
		result = ForecastStorage.validate_forecast_init(2026120812)

		assert_equal "forecast init must be a string", result
	end

	def test_record_failed_retrieval
		location_id = create_test_location
		retrieved_at = "2026-12-08T16:00:00Z"

		retrieval_id = ForecastStorage.record_failed_retrieval(
			location_id,
			retrieved_at
		)

		retrieval = DB.execute(
			"SELECT forecast_init, status, received_count, valid_count, invalid_count
			FROM retrievals WHERE id = ?",
			[retrieval_id]
		).first

		assert_nil retrieval[0]
		assert_equal "failed", retrieval[1]
		assert_equal 0, retrieval[2]
		assert_equal 0, retrieval[3]
		assert_equal 0, retrieval[4]
	end

	def test_store_forecast_rejects_non_hash
		result = ForecastStorage.store_forecast(1, "2026-12-08T16:00:00Z", [])

		assert_equal "data must be a hash", result

		retrieval_count = DB.execute("SELECT COUNT(*) FROM retrievals").first[0]
		assert_equal 0, retrieval_count
	end

	def test_store_forecast_rejects_invalid_init
		data = {
			"init" => "2026-12-08 12:00",
			"dataseries" => []
		}

		result = ForecastStorage.store_forecast(1, "2026-12-08T16:00:00Z", data)

		assert_equal "forecast init must have a valid YYYYMMDDHH format", result

		retrieval_count = DB.execute("SELECT COUNT(*) FROM retrievals").first[0]
		assert_equal 0, retrieval_count
	end

	def test_store_forecast_rejects_non_array_dataseries
		data = {
			"init" => "2026120812",
			"dataseries" => "not an array"
		}

		result = ForecastStorage.store_forecast(1, "2026-12-08T16:00:00Z", data)

		assert_equal "dataseries must be an array", result

		retrieval_count = DB.execute("SELECT COUNT(*) FROM retrievals").first[0]
		assert_equal 0, retrieval_count
	end

	def test_store_forecast_with_empty_dataseries
		location_id = create_test_location
		data = {
			"init" => "2026120812",
			"dataseries" => []
		}

		retrieval_id = ForecastStorage.store_forecast(
			location_id,
			"2026-12-08T16:00:00Z",
			data
		)

		retrieval = DB.execute(
			"SELECT status, expected_count, received_count, valid_count, invalid_count
			FROM retrievals WHERE id = ?",
			[retrieval_id]
		).first

		assert_equal "empty", retrieval[0]
		assert_equal ForecastStorage::EXPECTED_TIMEPOINTS.length, retrieval[1]
		assert_equal 0, retrieval[2]
		assert_equal 0, retrieval[3]
		assert_equal 0, retrieval[4]
	end

	def test_store_complete_forecast
		location_id = create_test_location
		data = valid_forecast_data

		retrieval_id = ForecastStorage.store_forecast(
			location_id,
			"2026-12-08T16:00:00Z",
			data
		)

		retrieval = DB.execute(
			"SELECT status, expected_count, received_count, valid_count, invalid_count
			FROM retrievals WHERE id = ?",
			[retrieval_id]
		).first

		assert_equal "complete", retrieval[0]
		assert_equal ForecastStorage::EXPECTED_TIMEPOINTS.length, retrieval[1]
		assert_equal ForecastStorage::EXPECTED_TIMEPOINTS.length, retrieval[2]
		assert_equal ForecastStorage::EXPECTED_TIMEPOINTS.length, retrieval[3]
		assert_equal 0, retrieval[4]
	end

	def test_store_forecast_persists_all_entries
		location_id = create_test_location
		data = valid_forecast_data

		retrieval_id = ForecastStorage.store_forecast(
			location_id,
			"2026-12-08T16:00:00Z",
			data
		)

		entries = DB.execute(
			"SELECT sequence_number, timepoint, temp2m, status
			FROM forecast_entries
			WHERE retrieval_id = ?
			ORDER BY sequence_number",
			[retrieval_id]
		)

		assert_equal ForecastStorage::EXPECTED_TIMEPOINTS.length, entries.length
		assert_equal [1, 3, 10.0, "valid"], entries.first
		assert_equal [ForecastStorage::EXPECTED_TIMEPOINTS.length, ForecastStorage::EXPECTED_TIMEPOINTS.last, 10.0, "valid"], entries.last
	end

	def test_store_incomplete_forecast
		location_id = create_test_location
		data = valid_forecast_data
		data["dataseries"].pop

		retrieval_id = ForecastStorage.store_forecast(
			location_id,
			"2026-12-08T16:00:00Z",
			data
		)

		retrieval = DB.execute(
			"SELECT status, expected_count, received_count, valid_count, invalid_count
			FROM retrievals WHERE id = ?",
			[retrieval_id]
		).first

		assert_equal "incomplete", retrieval[0]
		assert_equal ForecastStorage::EXPECTED_TIMEPOINTS.length, retrieval[1]
		assert_equal ForecastStorage::EXPECTED_TIMEPOINTS.length - 1, retrieval[2]
		assert_equal ForecastStorage::EXPECTED_TIMEPOINTS.length - 1, retrieval[3]
		assert_equal 0, retrieval[4]
	end

	def test_store_forecast_with_invalid_entry
		location_id = create_test_location
		data = valid_forecast_data
		data["dataseries"][0]["temp2m"] = "not a temperature"

		retrieval_id = ForecastStorage.store_forecast(
			location_id,
			"2026-12-08T16:00:00Z",
			data
		)

		retrieval = DB.execute(
			"SELECT status, received_count, valid_count, invalid_count
			FROM retrievals WHERE id = ?",
			[retrieval_id]
		).first

		assert_equal "incomplete", retrieval[0]
		assert_equal ForecastStorage::EXPECTED_TIMEPOINTS.length, retrieval[1]
		assert_equal ForecastStorage::EXPECTED_TIMEPOINTS.length - 1, retrieval[2]
		assert_equal 1, retrieval[3]
	end

	def test_store_forecast_preserves_invalid_entry
		location_id = create_test_location
		data = valid_forecast_data
		data["dataseries"][0]["temp2m"] = "not a temperature"

		retrieval_id = ForecastStorage.store_forecast(
			location_id,
			"2026-12-08T16:00:00Z",
			data
		)

		entry = DB.execute(
			"SELECT sequence_number, timepoint, temp2m, raw_data, status
			FROM forecast_entries
			WHERE retrieval_id = ? AND sequence_number = 1",
			[retrieval_id]
		).first

		assert_equal 1, entry[0]
		assert_equal 3, entry[1]
		assert_nil entry[2]
		assert_equal '{"timepoint":3,"temp2m":"not a temperature"}', entry[3]
		assert_equal "invalid", entry[4]
	end

	def test_complete_forecast_returns_true_for_expected_timepoints
		dataseries = valid_forecast_data["dataseries"]

		result = ForecastStorage.complete_forecast?(dataseries)

		assert_equal true, result
	end

	def test_complete_forecast_returns_false_for_missing_timepoint
		dataseries = valid_forecast_data["dataseries"]
		dataseries.pop

		result = ForecastStorage.complete_forecast?(dataseries)

		assert_equal false, result
	end

	def test_complete_forecast_returns_false_for_duplicate_timepoint
		dataseries = valid_forecast_data["dataseries"]
		dataseries[1]["timepoint"] = 3

		result = ForecastStorage.complete_forecast?(dataseries)

		assert_equal false, result
	end

	def test_complete_forecast_returns_false_for_non_array
		result = ForecastStorage.complete_forecast?("not an array")

		assert_equal false, result
	end

	def test_store_entry_with_valid_entry
		location_id = create_test_location
		retrieval_id = ForecastStorage.create_retrieval(
			location_id,
			"2026-12-08T16:00:00Z",
			"2026120812"
		)

		result = ForecastStorage.store_entry(
			retrieval_id,
			{"timepoint" => 3, "temp2m" => 10},
			1
		)

		entry = DB.execute(
			"SELECT sequence_number, timepoint, temp2m, raw_data, status
			FROM forecast_entries WHERE retrieval_id = ?",
			[retrieval_id]
		).first

		assert_equal "valid", result
		assert_equal 1, entry[0]
		assert_equal 3, entry[1]
		assert_equal 10.0, entry[2]
		assert_equal '{"timepoint":3,"temp2m":10}', entry[3]
		assert_equal "valid", entry[4]
	end

	def test_store_entry_with_invalid_temperature
		location_id = create_test_location
		retrieval_id = ForecastStorage.create_retrieval(
			location_id,
			"2026-12-08T16:00:00Z",
			"2026120812"
		)

		result = ForecastStorage.store_entry(
			retrieval_id,
			{"timepoint" => 3, "temp2m" => "invalid"},
			1
		)

		entry = DB.execute(
			"SELECT sequence_number, timepoint, temp2m, raw_data, status
			FROM forecast_entries WHERE retrieval_id = ?",
			[retrieval_id]
		).first

		assert_equal "invalid", result
		assert_equal 1, entry[0]
		assert_equal 3, entry[1]
		assert_nil entry[2]
		assert_equal '{"timepoint":3,"temp2m":"invalid"}', entry[3]
		assert_equal "invalid", entry[4]
	end

	def test_update_retrieval
		location_id = create_test_location
		retrieval_id = ForecastStorage.create_retrieval(
			location_id,
			"2026-12-08T16:00:00Z",
			"2026120812"
		)

		ForecastStorage.update_retrieval(
			retrieval_id,
			ForecastStorage::EXPECTED_TIMEPOINTS.length,
			ForecastStorage::EXPECTED_TIMEPOINTS.length,
			ForecastStorage::EXPECTED_TIMEPOINTS.length - 1,
			1,
			"incomplete"
		)

		retrieval = DB.execute(
			"SELECT expected_count, received_count, valid_count, invalid_count, status
			FROM retrievals WHERE id = ?",
			[retrieval_id]
		).first

		assert_equal [ForecastStorage::EXPECTED_TIMEPOINTS.length, ForecastStorage::EXPECTED_TIMEPOINTS.length, ForecastStorage::EXPECTED_TIMEPOINTS.length - 1, 1, "incomplete"], retrieval
	end

	def test_store_forecast_rolls_back_on_database_error
		location_id = create_test_location

		DB.execute(<<~SQL)
			CREATE TEMP TRIGGER reject_forecast_entry
			BEFORE INSERT ON forecast_entries
			BEGIN
				SELECT RAISE(ABORT, 'forced database error');
			END;
		SQL

		assert_raises(SQLite3::ConstraintException) do
			ForecastStorage.store_forecast(
				location_id,
				"2026-12-08T16:00:00Z",
				valid_forecast_data
			)
		end

		retrieval_count = DB.execute(
			"SELECT COUNT(*) FROM retrievals"
		).first[0]

		entry_count = DB.execute(
			"SELECT COUNT(*) FROM forecast_entries"
		).first[0]

		assert_equal 0, retrieval_count
		assert_equal 0, entry_count
	ensure
		DB.execute("DROP TRIGGER IF EXISTS reject_forecast_entry")
	end

end