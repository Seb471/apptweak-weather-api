# AppTweak Weather API

A Ruby backend API that stores geographic locations and provides daily minimum and maximum forecast temperatures using the [7timer ASTRO API](https://www.7timer.info/doc.php).

The application stores forecast retrievals in SQLite, preserves historical forecast data, and serves the most recent sufficiently recent complete retrieval.

## Features

- Create and store locations using latitude, longitude and an IANA timezone.
- Retrieve forecast temperatures for a requested date range.
- Store multiple forecast retrievals instead of overwriting previous data.
- Preserve invalid forecast entries for traceability.
- Distinguish complete, incomplete, empty and failed retrievals.
- Calculate daily minimum and maximum temperatures using the location's local timezone.
- Account for daylight-saving transitions when determining daily forecast coverage.
- Retrieve forecasts automatically every eight hours.
- Handle unavailable or insufficient forecast data gracefully.

## Requirements

- Ruby 3.4 or compatible version
- Bundler
- SQLite (provided through the Ruby `sqlite3` gem)

## Installation

Clone the repository:

```bash
git clone <repository-url>
cd apptweak-weather-api
```

Install the dependencies:

```bash
bundle install
```

The SQLite database is created automatically when the application initializes. Its file is named `weather.db` and is stored in the project directory.

## Running the API

Start the Sinatra application:

```bash
bundle exec ruby app.rb
```

The API will be available at:

`http://localhost:4567`

## Running the tests

Run the complete automated test suite from the project directory:

```bash
bundle exec rake
```

Latest recorded result:

- 105 runs
- 211 assertions
- 0 failures
- 0 errors
- 0 skips

The suite covers location and forecast validation, forecast storage, forecast service behaviour, API routes and the weather client.

## API endpoints

### Create a location

`POST /locations`

Creates and stores a location.

**Request body:**

```json
{
  "slug": "brussels",
  "latitude": 50.8503,
  "longitude": 4.3517,
  "timezone": "Europe/Brussels"
}
```

The timezone is required by this implementation and must be a valid IANA timezone identifier. It is supplied by the client; the application does not look it up from the coordinates.

**Responses:**

| HTTP status | Meaning |
|---|---|
| `201 Created` | Location successfully created |
| `400 Bad Request` | Invalid JSON or location data |
| `409 Conflict` | A location with that slug already exists |

**Example:**

```bash
curl -X POST http://localhost:4567/locations \
  -H "Content-Type: application/json" \
  -d '{"slug":"brussels","latitude":50.8503,"longitude":4.3517,"timezone":"Europe/Brussels"}' \
  -w '\n'
```

### Retrieve daily forecast temperatures

`GET /forecast`

Returns daily minimum and maximum forecast temperatures for a saved location over a requested date range.

**Query parameters:**

| Parameter | Description |
|---|---|
| `slug` | Slug of the saved location |
| `start_date` | First requested date (`YYYY-MM-DD`) |
| `end_date` | Last requested date (`YYYY-MM-DD`) |

Both dates are inclusive.

**Example:**

```bash
curl "http://localhost:4567/forecast?slug=brussels&start_date=2026-12-08&end_date=2026-12-10" \
  -w '\n'
```

**Example response:**

```json
[
  {
    "date": "2026-12-08",
    "min-forecasted": 1.0,
    "max-forecasted": 4.0,
    "status": "complete"
  },
  {
    "date": "2026-12-09",
    "min-forecasted": 4.0,
    "max-forecasted": 9.0,
    "status": "complete"
  },
  {
    "date": "2026-12-10",
    "min-forecasted": null,
    "max-forecasted": null,
    "status": "unavailable",
    "reason": "insufficient_forecast_coverage"
  }
]
```

A date is marked `complete` only when all expected forecast timepoints for that local calendar day are available and valid.

When coverage is insufficient, the API returns null minimum and maximum values and marks the date as `unavailable`.

**Possible HTTP responses:**

| HTTP status | Meaning |
|---|---|
| `200 OK` | Forecast response returned |
| `400 Bad Request` | Invalid query parameters or dates |
| `404 Not Found` | No saved location exists with the requested slug |
| `503 Service Unavailable` | No sufficiently recent complete forecast retrieval is available |

A `503` response has the following structure:

```json
{
  "error": "Forecast unavailable",
  "details": "No sufficiently recent complete forecast is available for this location."
}
```

## Forecast data and retrieval

### External data source

The application uses the 7timer machine-readable ASTRO endpoint:

`https://www.7timer.info/bin/astro.php`

Temperature values come exclusively from the `temp2m` field, representing temperature at two metres above ground, in degrees Celsius.

The provider returns forecast entries at three-hour intervals. Each entry contains a `timepoint`, expressed as hours after the forecast initialization time.

### Retrieval history

Each retrieval attempt is stored separately.

Retrievals are classified as:
- `complete`: all expected entries were received and validated.
- `incomplete`: some entries are missing or invalid.
- `empty`: no forecast entries were received.
- `failed`: the retrieval operation failed.

Individual forecast entries are also classified as `valid` or `invalid`. Their original JSON data and sequence order are preserved.

### Forecast selection

The API serves the latest complete retrieval that is no more than 12 hours old.

If a newer retrieval is incomplete, empty or failed, the application can fall back to an older complete retrieval, provided it still meets the freshness requirement.

Entries from different retrievals are never combined.

### Timezones and daily aggregation

Each location has a mandatory IANA timezone.

The forecast initialization value is interpreted as a UTC date/time. Forecast timestamps are calculated by adding each entry's timepoint offset to that initialization time. They are then converted to the location's timezone before being assigned to a local calendar date.

The calculated timestamp is used as the date-assignment reference. The provider documentation does not establish whether a three-hour temperature value represents the start, centre or end of its forecast window.

Daily completeness is calculated using the actual local day boundaries, accounting for daylight-saving transitions. The implementation does not assume every local calendar day always has eight readings.

## Scheduled forecast retrieval

Forecasts are retrieved automatically every eight hours through a system cron job.

The scheduler is implemented in `scheduler.rb`.

To execute it manually:

```bash
bundle exec ruby scheduler.rb
```

The scheduler:
- Iterates over all saved locations.
- Retrieves and stores a forecast for each location.
- Handles failures independently so that one location does not prevent others from being processed.
- Prints a summary of the retrieval run.

The cron job redirects output to `scheduler.log`.

To configure the schedule, edit the user's crontab:

```bash
crontab -e
```

Add an entry similar to the following, replacing the project path with its actual location:

```cron
0 */8 * * * cd /path/to/apptweak-weather-api && bundle exec ruby scheduler.rb >> /path/to/apptweak-weather-api/scheduler.log 2>&1
```

The cron environment must be able to locate the correct Ruby and Bundler executables. If Ruby is managed through a version manager, configure the required `PATH` or use absolute executable paths.

The schedule runs at 00:00, 08:00 and 16:00 according to the cron daemon's system timezone, which may differ from a location's timezone.

Newly created locations are processed during the next scheduled retrieval; creating a location does not trigger an immediate forecast request.

## Project structure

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

- `app.rb`: Sinatra API routes.
- `database.rb`: SQLite connection and database schema.
- `weather_client.rb`: communication with the 7timer API.
- `forecast_storage.rb`: forecast validation and persistence.
- `forecast_service.rb`: retrieval orchestration, selection and daily aggregation.
- `scheduler.rb`: scheduled retrieval entry point.
- `validators/`: request and forecast validation.
- `test/`: automated tests and shared test support.
- `Rakefile`: test task configuration.

The local database files (`weather.db` and `test/weather_test.db`) and `scheduler.log` are runtime artifacts and are excluded through `.gitignore`.

## AI assistance

ChatGPT was used as a programming companion throughout the development of this project.

The collaboration focused on:
- Explaining Ruby concepts and comparing them with Python and Smalltalk.
- Discussing architecture and data modelling decisions.
- Providing incremental implementation guidance and debugging assistance.
- Reviewing code and helping design tests.
- Maintaining project documentation.

The implementation was developed interactively: code was written and tested by the developer, with suggestions reviewed and adapted throughout the process. Architectural decisions were considered in relation to the assignment's requirements, and suggestions that did not fit the intended design were not automatically adopted.

The developer remains responsible for the final implementation and its understanding.

## Additional project information

The archive/ directory contains eight ZIP snapshots of the project, preserved as a record of its evolution during development.
