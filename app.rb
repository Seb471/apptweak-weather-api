require "sinatra"
require "json"
require "date"
require_relative "validators/location_validator"
require_relative "validators/forecast_validator"
require_relative "database"
require_relative "forecast_service"

get "/forecast" do
	content_type :json

	validation_error = ForecastValidator.validate_forecast(params)

	if validation_error
		halt 400, JSON.generate({
			error: "Invalid forecast",
			details: validation_error
		})
	end

	location = DB.execute(
		"SELECT id FROM locations WHERE slug = ?",
		[params["slug"]]
	).first

	unless location
		halt 404, JSON.generate({
			error: "Not found",
			details: "No location found with the provided slug"
		})
	end

	retrieval = ForecastService.latest_usable_retrieval(location[0])

	unless retrieval
		halt 503, JSON.generate({
			error: "Forecast unavailable",
			details: "No sufficiently recent complete forecast is available for this location."
		})
	end

	results = ForecastService.daily_forecast(
		retrieval[0],
		Date.iso8601(params["start_date"]),
		Date.iso8601(params["end_date"])
	)

	JSON.generate(results)
end

post "/locations" do
	content_type :json

	request_body = request.body.read
	
	#Invalid body error handling
	begin
		data = JSON.parse(request_body)
	rescue JSON::ParserError => error
		halt 400, JSON.generate({
			error: "Invalid JSON",
			details: error.message
		})
	end

	#Validation
	validation_error = LocationValidator.validate_location(data)

	if validation_error
		halt 400, JSON.generate({
			error: "Invalid location",
			details: validation_error
		})
	end

	#DB execution with rescue
	begin
		DB.execute(
			"INSERT INTO locations (slug, latitude, longitude, timezone) VALUES (?, ?, ?, ?)",
			[data["slug"], data["latitude"], data["longitude"], data["timezone"]]
		)
	rescue SQLite3::ConstraintException => error
		if error.message.include?("UNIQUE constraint failed: locations.slug")
			halt 409, JSON.generate({
				error: "Database constraint violation",
				details: error.message
			})
		else
			raise
		end
	end
	status 201

	JSON.generate({
		slug: data["slug"],
		latitude: data["latitude"],
		longitude: data["longitude"],
		timezone: data["timezone"]
	})
end