# AppTweak Weather API — Project Context

## 1. Objective

Build a Ruby backend API for the AppTweak recruitment case.

The API must:
- Allow clients to create and store locations.
- Retrieve forecast temperatures for saved locations over a requested date range.
- Return daily minimum and maximum temperatures as JSON.
- Use the 7timer machine-readable ASTRO endpoint as the temperature data source.
- Preserve forecast retrieval history so historical forecast information can be retained.
- Handle invalid requests, unavailable data and incomplete retrievals gracefully.

There is no frontend, authentication or user-management requirement.

## 2. Learning approach

The user is learning Ruby while implementing the assignment.

- Explain concepts progressively.
- Compare Ruby to Python and Smalltalk where useful.
- The user writes the code; provide guidance, explanations and debugging.
- Avoid providing complete implementations unless requested.
- Give explicit instructions about whether code belongs in a terminal, IRB or a project file.
- Ruby code examples should use tabs for indentation.

## 3. Technology and environment

- Operating system: Ubuntu 24.04 via WSL2
- Ruby: 3.4.13
- Bundler: 2.6.9
- Sinatra: 4.2.2
- Puma: 8.1.4
- SQLite: via the `sqlite3` Ruby gem (2.10.2)
- TZInfo: 2.0.6
- Database: SQLite
- GitHub: private repository delivery intended; Git workflow still to be completed

Project directory:

`~/apptweak-weather-api`

The application runs locally on port 4567.

## 4. Current project structure

```text
apptweak-weather-api/
├── .gitignore
├── DECISIONS.md
├── Gemfile
├── Gemfile.lock
├── PROJECT_CONTEXT.md
├── README.md
├── Rakefile
├── app.rb
├── database.rb
├── forecast_service.rb
├── forecast_storage.rb
├── scheduler.rb
├── test/
│   ├── app_test.rb
│   ├── forecast_service_test.rb
│   ├── forecast_storage_test.rb
│   ├── forecast_validator_test.rb
│   ├── location_validator_test.rb
│   ├── support.rb
│   ├── test_helper.rb
│   └── weather_client_test.rb
├── validators/
│   ├── forecast_validator.rb
│   └── location_validator.rb
└── weather_client.rb
```

The SQLite database and its auxiliary files, along with `scheduler.log`, are excluded through `.gitignore`.

## 5. Current implementation status

### Environment and application

- Ruby environment configured and working.
- Dependencies installed through Bundler.
- Sinatra application implemented.
- Local server runs on port 4567.

### Location validation

Implemented in `validators/location_validator.rb`.

The `LocationValidator` module currently provides:

- `validate_slug`
- `validate_latitude`
- `validate_longitude`
- `validate_timezone`
- `validate_location`

Validation methods return `nil` when valid or an explanatory String when invalid.

Slug rules:
- Only lowercase ASCII letters, digits and single hyphens.
- Cannot start or end with a hyphen.
- Consecutive hyphens are not allowed.

Latitude must be numeric and between -90 and 90.

Longitude must be numeric and between -180 and 180.

Timezone must be a valid IANA timezone identifier, validated through TZInfo.

Location creation requires:
- `slug`
- `latitude`
- `longitude`
- `timezone`

### Database

Implemented in `database.rb`.

- SQLite connection is created when the file is required.
- Database path is anchored to the project directory using `__dir__`.
- SQLite foreign-key enforcement is enabled.
- The `locations`, `retrievals` and `forecast_entries` tables are created if they do not already exist.

#### Locations

Stores saved locations.

- `id`
- `slug`
- `latitude`
- `longitude`
- `timezone`

Constraints enforce unique slugs and valid coordinate ranges.

#### Retrievals

Stores individual attempts to retrieve forecasts for a location.

Columns:
- `id`
- `location_id`
- `retrieved_at`
- `forecast_init`
- `status`
- `expected_count`
- `received_count`
- `valid_count`
- `invalid_count`

Allowed retrieval statuses:
- `complete`
- `incomplete`
- `empty`
- `failed`

`forecast_init` is nullable so failed retrieval attempts can be recorded without a forecast initialization time.

#### Forecast entries

Stores individual forecast entries belonging to a retrieval.

Columns:
- `id`
- `retrieval_id`
- `sequence_number`
- `timepoint`
- `temp2m`
- `raw_data`
- `status`

Entry status is either `valid` or `invalid`.

The original JSON representation is preserved in `raw_data`. Parsed fields are stored separately when valid.

The combination of `retrieval_id` and `sequence_number` is unique.

### Weather client

Implemented in `weather_client.rb`.

`WeatherClient.fetch_forecast(latitude, longitude)`:

- Calls the 7timer ASTRO endpoint.
- Requests JSON and metric units.
- Uses `temp2m` as the temperature field.
- Configures connection and read timeouts.
- Handles expected network and HTTP errors.
- Parses JSON and validates the basic response structure.
- Raises `WeatherClient::Error` when retrieval fails or the response is invalid.

The client has been tested against the live API.

The observed ASTRO response contains:
- `product`
- `init`
- `dataseries`

The observed `dataseries` contains 24 entries with timepoints from 3 to 72, in increments of 3.

### Forecast storage

Implemented in `forecast_storage.rb`.

The `ForecastStorage` module currently provides:

- `validate_forecast_init`
- `create_retrieval`
- `record_failed_retrieval`
- `store_entry`
- `update_retrieval`
- `complete_forecast?`
- `store_forecast`

Important behaviour:

- Validates the forecast initialization timestamp.
- Validates the dataseries structure.
- Preserves valid and invalid entries.
- Stores raw JSON for each entry.
- Records original sequence numbers.
- Uses a database transaction to store a retrieval and all its entries atomically.
- Records empty retrievals separately.
- Records failed retrieval attempts separately.
- Counts expected, received, valid and invalid entries.

The current completeness rule expects exactly these timepoints:

`3, 6, 9, ..., 69, 72`

All must appear exactly once and in the expected order. All entries must pass validation for the retrieval to be marked complete.

The expected count is currently 24.

Manual tests have confirmed:
- A valid 24-entry response is stored as complete.
- A response with a missing entry is stored as incomplete.
- Invalid entries are retained and counted.
- Failed retrieval records can be created.
- A deliberate database insertion failure rolls back the retrieval transaction.

### Forecast service

Implemented in `forecast_service.rb`.

The `ForecastService` module currently provides:

- `retrieve_forecast`
- `retrieve_all_forecasts`
- `latest_usable_retrieval`
- `get_retrieval_entries`
- `get_retrieval_context`
- `group_entries_by_local_date`
- `expected_timepoints_for_local_date`
- `complete_local_date?`
- `daily_temperature_summary`
- `daily_forecast`

#### Forecast retrieval

`retrieve_forecast(slug)`:
- Looks up the location by slug.
- Retrieves its coordinates.
- Calls the weather client.
- Stores successful retrievals.
- Records failed retrieval attempts when the weather client raises `WeatherClient::Error`.
- Returns the retrieval ID, or `nil` if the location does not exist.

`retrieve_all_forecasts`:
- Iterates over all saved locations.
- Calls `retrieve_forecast` for each location.
- Handles unexpected errors independently for each location.
- Continues processing other locations if one location fails.
- Prints a summary with the number of locations processed and failures, followed by an indented result for each location.

#### Retrieval selection

`latest_usable_retrieval`:
- Selects complete retrievals for a location.
- Orders them newest first.
- Returns the newest retrieval no more than 12 hours old.
- Rejects timestamps in the future.
- Skips incomplete, empty and failed retrievals.

`get_retrieval_entries` loads valid entries in their original sequence order.

`get_retrieval_context` retrieves the forecast initialization time and location timezone for a retrieval.

#### Daily aggregation

Forecast timestamps are calculated by adding each entry's timepoint offset to the forecast initialization time.

The resulting timestamps are converted to the location's timezone and grouped by local calendar date.

Expected timepoints for a local date are calculated using its actual local start and end boundaries. This accounts for daylight-saving transitions, where local days can have 23 or 25 hours.

A daily minimum and maximum are returned only when all expected timepoints for that date are present.

If coverage is insufficient, the date is returned with null minimum and maximum values and an unavailable status.

Manual tests have confirmed:
- Successful forecast retrieval.
- Failed retrieval recording.
- Location lookup.
- Selection of a usable complete retrieval.
- Local date grouping.
- Expected daily coverage calculation.
- Complete and unavailable daily summaries.

## 6. API routes

Implemented in `app.rb`.

| Route | Current status |
|---|---|
| `GET /forecast` | Implemented and tested |
| `POST /locations` | Implemented and tested |

The temporary root and hello test routes are not present in the current application.

### POST /locations

- Parses the JSON request body.
- Handles invalid JSON.
- Validates slug, coordinates and timezone.
- Inserts the location using a parameterized SQL query.
- Returns HTTP 201 on success.
- Returns HTTP 400 for invalid input.
- Returns HTTP 409 for duplicate slugs.

### GET /forecast

Accepts the following query parameters:
- `slug`
- `start_date`
- `end_date`

The endpoint:
- Validates the slug and both dates.
- Checks that the start date is before or equal to the end date.
- Checks whether the requested location exists.
- Selects the latest usable complete retrieval.
- Returns HTTP 503 if no sufficiently recent complete retrieval exists.
- Aggregates daily temperatures for the requested date range.
- Returns HTTP 200 with a JSON array when a usable retrieval exists.

A complete date has the following structure:

```json
{
  "date": "2026-12-08",
  "min-forecasted": 1.0,
  "max-forecasted": 4.0,
  "status": "complete"
}
```

A date with insufficient coverage has the following structure:

```json
{
  "date": "2026-12-07",
  "min-forecasted": null,
  "max-forecasted": null,
  "status": "unavailable",
  "reason": "insufficient_forecast_coverage"
}
```

If no sufficiently recent complete retrieval exists, the endpoint returns HTTP 503 with a JSON error response.

## 7. Forecast date and timezone handling

The location timezone is mandatory and stored as an IANA identifier.

The forecast initialization value is parsed as a UTC date/time.

Each forecast timestamp is calculated by adding its `timepoint` offset in hours to the initialization time.

The resulting timestamp is converted to the location's timezone before determining its local calendar date.

The agreed interpretation is to assign each temperature to the local calendar date of its calculated timestamp.

The documentation does not establish whether a 3-hour temperature value represents the start, centre or end of its forecast window. The application therefore uses the calculated timestamp as its date-assignment reference.

Daily min/max values are only reported when all expected timepoints for that local day are present and valid.

Expected daily coverage accounts for daylight-saving transitions. The implementation does not assume every local calendar day always has eight readings.

## 8. Forecast retrieval scheduling

Implemented through `scheduler.rb` and the system cron service.

`scheduler.rb` requires `forecast_service.rb` and calls:

`ForecastService.retrieve_all_forecasts`

The cron job:
- Runs every 8 hours, at 00:00, 08:00 and 16:00 according to the cron daemon's system timezone.
- Changes to the project directory before execution.
- Uses the project's Bundler environment.
- Executes `scheduler.rb`.
- Redirects standard output and standard error to `scheduler.log`.

The cron job is configured in the user's personal crontab.

The scheduler has been tested both manually and through cron. A temporary every-minute schedule confirmed that all saved locations were processed automatically. The schedule was subsequently restored to every 8 hours.

The log contains a summary line followed by an indented result for each location. Successful runs and deliberate failure tests have confirmed the output format.

New locations do not trigger immediate retrievals; they are processed during the next scheduled run.

## 9. Agreed forecast serving behaviour

- Preserve multiple retrievals rather than overwriting previous forecasts.
- Serve only complete retrievals.
- Select the newest complete retrieval that is no more than 12 hours old.
- Fall back to an older complete retrieval if a newer attempt is incomplete, empty or failed.
- Apply freshness to the entire retrieval, not individual entries.
- Do not mix entries from different retrievals.
- Newly registered locations wait for the next scheduled retrieval instead of triggering an immediate fetch.

If no sufficiently recent complete retrieval exists, return HTTP 503.

When a usable retrieval exists, return every requested date:
- Complete date: daily minimum and maximum, with `status: "complete"`.
- Insufficient coverage: null minimum and maximum, with `status: "unavailable"` and a reason.

## 10. Remaining work

### Implementation and quality

1. Decide how to handle requested dates outside the provider's forecast horizon.
2. Decide the historical retention period and whether old retrievals should be cleaned up.
3. Verify the implementation against the complete recruitment case requirements.

The automated test suite is implemented and currently passes:

- 105 runs
- 211 assertions
- 0 failures
- 0 errors
- 0 skips

Tests cover location and forecast validation, storage, forecast service behaviour, API routes and the weather client.

### Documentation and delivery

1. Finalize the README and this project context document.
2. Review the documentation together with the technical decisions.
3. Commit the project and deliver it through a private GitHub repository.

## 11. Working conventions

- The user writes the Ruby code; provide progressive guidance rather than full implementations unless requested.
- When a file has been edited during an active IRB session, recommend `load "filename.rb"` to reload it.
- Restart the application server when changes to the running Sinatra application require it.
- Keep implementation steps small and test each meaningful change before moving on.

## 12. AI collaboration
This project was developed collaboratively with ChatGPT (OpenAI).

ChatGPT was used as a programming mentor and development assistant to:
- Explain Ruby concepts and programming patterns.
- Discuss architecture and technical alternatives.
- Help debug errors and reason about implementation choices.
- Review code and suggest improvements.
The candidate remained actively involved throughout development, writing and testing the code, evaluating suggestions, and making the final technical decisions.

AI-generated suggestions were not accepted automatically; they were discussed, understood and adapted where appropriate.

## 13. Additional project information

The archive/ directory contains eight ZIP snapshots of the project, preserved as a record of its evolution during development.
