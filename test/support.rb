module TestSupport

	def create_test_location
		DB.execute(
			"INSERT INTO locations (slug, latitude, longitude, timezone) VALUES (?, ?, ?, ?)",
			["test-location", 50.85, 4.35, "Europe/Brussels"]
		)

		DB.last_insert_row_id
	end

end