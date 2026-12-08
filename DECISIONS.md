# AppTweak Weather API — Technical Decisions

This document records the technical and architectural decisions made during the project, including their reasoning and implementation status.

## 1. Technology choices

| Topic | Decision | Status |
|---|---|---|
| Language | Ruby 3.4 | Implemented |
| Web framework | Sinatra | Implemented |
| Web server | Puma | Implemented |
| Database | SQLite | Implemented |
| Development environment | Ubuntu 24.04 via WSL2 | Implemented |
| Timezone handling | TZInfo | Implemented |

## 2. Location management

### Location slugs

**Decision:** Slugs must contain only lowercase ASCII letters (`a-z`), digits (`0-9`) and hyphens (`-`).

They cannot start or end with a hyphen. Consecutive hyphens are not allowed.

**Reasoning:** Predictable URL-safe identifiers without ambiguity in URL routing.

**Status:** Implemented in `LocationValidator`.

### Coordinates

**Decision:**
- Latitude must be numeric and between -90 and 90.
- Longitude must be numeric and between -180 and 180.

**Reasoning:** Reject invalid geographic coordinates before database insertion.

**Status:** Implemented in Ruby validation and SQLite constraints.

### Database-level constraints

**Decision:** Keep database constraints even when equivalent Ruby validation exists.

**Reasoning:** Ruby validation provides understandable client errors, while database constraints protect data integrity at the persistence layer.

**Status:** Implemented.

### Duplicate slugs

**Decision:** Slugs must be unique.

**Reasoning:** Each saved location needs an unambiguous identifier.

**Status:** Implemented using SQLite's `UNIQUE` constraint. Duplicate creation requests return HTTP 409 Conflict.

### Location timezone

**Decision:** Each location must include an IANA timezone identifier, such as `Europe/Brussels`.

The timezone is supplied by the client when creating a location. The application does not perform automatic timezone lookup based on coordinates.

**Reasoning:** Forecast dates must be interpreted using the location's local calendar days. Requiring the timezone avoids adding another external lookup service.

**Status:** Implemented. `LocationValidator` validates the identifier using TZInfo, and the locations table stores it.

## 3. Forecast history architecture

### Separate locations, retrievals and forecast entries

**Decision:** Store locations, retrievals and forecast entries in three separate tables.

**Reasoning:** A retrieval represents an attempt to obtain a forecast. Individual entries represent the data received during that attempt. Separating them preserves retrieval history and allows individual entries to be validated independently.

**Status:** Implemented in SQLite.

### Preserve multiple retrievals

**Decision:** Do not overwrite previous forecast retrievals.

**Reasoning:** Keeping multiple retrievals preserves what was forecast at different retrieval times and makes historical forecast information possible.

**Status:** Implemented in storage logic.

### Retrieval timestamps

**Decision:** Store the retrieval timestamp separately from the forecast initialization time and the forecast timepoints.

**Reasoning:** These represent different time dimensions.

**Status:** Implemented. The retrieval timestamp is captured before the external request, so it represents the start of the retrieval attempt.

### Preserve malformed entries

**Decision:** Store malformed or invalid forecast entries in the same forecast-entry table as valid entries.

Preserve their raw values and sequence numbers, and mark them invalid.

**Reasoning:** Discarding malformed data loses traceability and makes it harder to diagnose source-data problems.

**Status:** Implemented in `ForecastStorage`.

### Explicit sequence numbers

**Decision:** Store the original sequence number of each forecast entry.

**Reasoning:** Database row order must not be relied upon to reconstruct the order of the source response.

**Status:** Implemented. Retrieval entries are explicitly ordered by sequence number when loaded.

## 4. Retrieval and entry statuses

**Decision:** Retrieval status and individual entry status must be separate.

They describe different things.

### Retrieval statuses

| Status | Meaning |
|---|---|
| `complete` | All expected timepoints are present, in the expected order, and all entries passed validation |
| `incomplete` | Some data was received, but entries were invalid or expected timepoints were missing or incorrect |
| `empty` | The retrieval completed but returned no entries |
| `failed` | The retrieval operation itself failed, for example because of a network or HTTP error |

### Entry statuses

| Status | Meaning |
|---|---|
| `valid` | The individual forecast entry passed validation |
| `invalid` | The entry could not be interpreted as valid forecast data |

**Reasoning:** A retrieval can contain valid entries and still be incomplete. Conversely, a failed retrieval is different from a successful retrieval that returned no data.

**Status:** Implemented in the database schema and forecast storage logic.

### Expected forecast coverage

**Decision:** For the current ASTRO implementation, a complete retrieval must contain exactly 24 timepoints:

`3, 6, 9, ... 69, 72`

Every expected timepoint must appear exactly once and in the expected order. Every entry must also pass validation.

**Reasoning:** Checking only the number of entries would not detect a duplicate timepoint replacing a missing one.

**Status:** Implemented in `ForecastStorage.complete_forecast?` and `store_forecast`.

The expected sequence reflects the observed ASTRO response and the current implementation's assumptions. The official documentation does not explicitly guarantee that exact sequence.

## 5. Forecast retrieval and serving

### External weather source

**Decision:** Use only the 7timer machine-readable ASTRO endpoint for temperature values.

Use `temp2m`, representing temperature at 2 metres, in degrees Celsius.

**Status:** Implemented in `WeatherClient`.

### Preserve historical forecasts

**Decision:** Preserve forecasts obtained from 7timer rather than attempting to retrieve past forecasts from the provider.

**Reasoning:** The application needs its own retrieval history to retain forecasts that the provider can no longer supply.

**Status:** Implemented in the storage layer.

### Do not overwrite valid data with failed or incomplete retrievals

**Decision:** Failed, empty or incomplete retrievals must not replace previously valid forecast data.

**Reasoning:** A temporary source failure should not make previously usable forecast information disappear.

**Status:** Implemented through separate retrieval records and retrieval statuses.

### Select the latest eligible retrieval

**Decision:** Serve data from the most recent complete retrieval that satisfies the freshness requirement.

If the latest retrieval is incomplete, empty or failed, fall back to the latest eligible complete retrieval.

**Status:** Implemented in `ForecastService` and integrated into the forecast endpoint.

### Freshness applies to the retrieval

**Decision:** Apply the freshness threshold to the retrieval as a whole rather than independently to each forecast entry.

**Reasoning:** Entries from different retrievals should not be mixed to construct a forecast response.

**Status:** Implemented in retrieval selection.

### Freshness threshold

**Decision:** A retrieval must be no more than 12 hours old to be eligible for serving.

**Reasoning:** This allows some tolerance for delayed scheduled retrievals while avoiding excessively stale forecasts.

**Status:** Implemented as `ForecastService::MAX_FORECAST_AGE`.

### Separate freshness from retention

**Decision:** Freshness and historical retention are separate policies.

A retrieval can remain stored for historical purposes after it is no longer fresh enough to serve as current forecast data.

**Status:** Architectural decision. Retention duration and cleanup strategy remain undecided.

## 6. Timezones and daily aggregation

### Local calendar days

**Decision:** Forecast dates are interpreted in the location's local timezone, not UTC.

**Reasoning:** Daily weather forecasts should correspond to the local calendar day at the requested location.

**Status:** Implemented using the stored location timezone and TZInfo.

### Timepoint conversion

**Decision:** Calculate a forecast timestamp by adding the entry's `timepoint` offset, in hours, to the forecast initialization time.

Convert that timestamp into the location's IANA timezone before determining its calendar date.

**Reasoning:** 7timer provides timepoints as offsets from the initialization time. The application needs local timestamps for daily aggregation.

**Status:** Implemented in `ForecastService`.

### Assignment of temperatures to dates

**Decision:** Assign each temperature to the local calendar date of its calculated forecast timestamp.

The documentation does not establish whether a 3-hour temperature value represents the start, centre or end of its forecast window. The application therefore uses the calculated timestamp as its date-assignment reference rather than inventing interval boundaries.

**Status:** Implemented.

### Full daily coverage

**Decision:** A daily minimum and maximum should only be reported when all expected forecast timepoints for that local calendar day are present and valid.

Do not assume that every local day always has exactly eight readings. Daylight-saving transitions can produce local days of 23 or 25 hours.

**Status:** Implemented. Expected coverage is calculated using local day boundaries and accounts for daylight-saving transitions.

## 7. Retrieval scheduling

### Periodic retrieval

**Decision:** Retrieve forecasts periodically for all saved locations using the system's cron scheduler.

**Reasoning:** The application needs to retain forecast history without requiring clients to trigger every retrieval. Cron provides a simple operating-system-level scheduling mechanism without introducing a Ruby background-job dependency.

**Status:** Implemented in `scheduler.rb` and configured through the user's crontab.

### Newly registered locations

**Decision:** A newly registered location waits for the next scheduled retrieval instead of triggering an immediate fetch.

**Reasoning:** Keeps retrieval behaviour consistent and separates location creation from the retrieval process.

**Status:** Implemented.

### Retrieval frequency

**Decision:** Run scheduled retrievals every 8 hours, at 00:00, 08:00 and 16:00 according to the cron daemon's system timezone.

**Reasoning:** Provides regular forecast history while keeping the retrieval frequency simple and configurable through cron.

**Status:** Implemented and tested. The cron job runs `scheduler.rb` using Bundler.

### Scheduler logging

**Decision:** Write a summary for each scheduled run, followed by an indented result for each processed location.

**Reasoning:** Makes it possible to inspect the outcome of scheduled retrievals without querying the database for every run.

**Status:** Implemented. Standard output and standard error are redirected to `scheduler.log`, which is excluded from Git.

### Failure isolation

**Decision:** An error affecting one location must not prevent the scheduler from attempting retrievals for the remaining locations.

**Reasoning:** A temporary failure for one location should not interrupt forecast collection for all other saved locations.

**Status:** Implemented. Errors are caught and reported per location.

### Retrieval frequency and retention

**Decision:** Retrieval frequency and retention duration are separate policies.

The retrieval frequency is set to 8 hours. The retention duration and cleanup strategy remain undecided.

**Status:** Retrieval frequency implemented; retention remains open.

## 8. API behaviour

### Location creation

Established status codes:

- `201 Created`: location successfully created.
- `400 Bad Request`: invalid JSON or invalid location data.
- `409 Conflict`: duplicate location slug.

**Status:** Implemented and tested.

### Forecast requests

Established status codes:

- `400 Bad Request`: invalid forecast query parameters.
- `404 Not Found`: requested location slug does not exist.
- `503 Service Unavailable`: no sufficiently recent complete retrieval is available.

**Status:** Implemented and tested.

### Daily response structure

**Decision:** Return every requested date when a usable retrieval exists.

A date with complete coverage contains its minimum and maximum temperatures and `status: "complete"`.

A date without sufficient coverage contains null minimum and maximum values, `status: "unavailable"` and the reason `insufficient_forecast_coverage`.

**Status:** Implemented in `ForecastService` and integrated into `GET /forecast`.

The response uses the following fields:

- `date`
- `min-forecasted`
- `max-forecasted`
- `status`
- `reason` (only when coverage is insufficient)

### Parameterized SQL

**Decision:** Use parameterized SQL queries for values supplied to database operations.

**Reasoning:** Keeps user-supplied values separate from SQL syntax and avoids SQL injection through those values.

**Status:** Implemented in database operations.

### Exception handling

**Decision:** Handle expected exceptions specifically. Unexpected exceptions should not be incorrectly reported as handled client errors.

For scheduled retrievals, unexpected errors are caught and logged per location so that processing can continue for other locations.

**Reasoning:** Avoid hiding programming errors while ensuring that one unexpected retrieval failure does not interrupt the entire scheduled collection run.

**Status:** Implemented in location creation, the weather client and scheduled retrieval processing.

## 9. Automated testing

**Decision:** Use Minitest for automated tests and Rake as the test task runner.

**Reasoning:** Provides a lightweight test setup that fits the Ruby application without introducing an additional test framework.

**Status:** Implemented. The test suite is run with `bundle exec rake`.

The latest recorded test run completed with:

- 105 runs
- 211 assertions
- 0 failures
- 0 errors
- 0 skips

The suite includes tests for location validation, forecast validation, forecast storage, forecast service behaviour, API routes and the weather client.

## 10. Remaining architectural questions

- Exact retention period and cleanup strategy.
- Behaviour for requested dates outside the provider's forecast horizon.

Further decisions or addenda can be recorded below as the project progresses.

The archive/ directory contains eight ZIP snapshots of the project, preserved as a record of its evolution during development.
