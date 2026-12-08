require_relative "test_helper"

class WeatherClientTest < Minitest::Test

	def with_http_response(response)
		http_class = Net::HTTP.singleton_class
		original_start = Net::HTTP.method(:start)

		http_class.send(:remove_method, :start)
		http_class.define_method(:start) do |*args, **kwargs, &block|
			response
		end

		begin
			yield
		ensure
			http_class.send(:remove_method, :start)
			http_class.define_method(:start, original_start)
		end
	end

	def test_fetch_forecast_returns_parsed_data
		response = Net::HTTPOK.new("1.1", "200", "OK")
		response_body = JSON.generate({
			"product" => "astro",
			"init" => "2026120818",
			"dataseries" => []
		})
		response.define_singleton_method(:body) { response_body }

		with_http_response(response) do
			result = WeatherClient.fetch_forecast(50.85, 4.35)

			assert_equal "astro", result["product"]
			assert_equal "2026120818", result["init"]
			assert_equal [], result["dataseries"]
		end
	end

	def test_fetch_forecast_raises_error_on_http_failure
		response = Net::HTTPInternalServerError.new("1.1", "500", "Internal Server Error")

		with_http_response(response) do
			error = assert_raises(WeatherClient::Error) do
				WeatherClient.fetch_forecast(50.85, 4.35)
			end

			assert_equal "7timer returned HTTP 500", error.message
		end
	end

	def test_fetch_forecast_raises_error_on_invalid_json
		response = Net::HTTPOK.new("1.1", "200", "OK")
		response.define_singleton_method(:body) { "this is not valid JSON" }

		with_http_response(response) do
			error = assert_raises(WeatherClient::Error) do
				WeatherClient.fetch_forecast(50.85, 4.35)
			end

			assert_match "7timer returned invalid JSON", error.message
		end
	end
  
	def test_fetch_forecast_raises_error_on_socket_error
		http_class = Net::HTTP.singleton_class
		original_start = Net::HTTP.method(:start)

		http_class.send(:remove_method, :start)
		http_class.define_method(:start) do |*args, **kwargs, &block|
			raise SocketError, "getaddrinfo: Name or service not known"
		end

		begin
			error = assert_raises(WeatherClient::Error) do
				WeatherClient.fetch_forecast(50.85, 4.35)
			end

			assert_match "Could not retrieve forecast from 7timer", error.message
			assert_match "getaddrinfo", error.message
		ensure
			http_class.send(:remove_method, :start)
			http_class.define_method(:start, original_start)
		end
	end

	def test_fetch_forecast_raises_error_on_invalid_response_structure
		response = Net::HTTPOK.new("1.1", "200", "OK")
		response.define_singleton_method(:body) do
			JSON.generate({
				"product" => "astro",
				"init" => "2026120818"
			})
		end

		with_http_response(response) do
			error = assert_raises(WeatherClient::Error) do
				WeatherClient.fetch_forecast(50.85, 4.35)
			end

			assert_equal "Invalid response structure from 7timer", error.message
		end
	end

	def test_fetch_forecast_raises_error_on_ssl_error
		http_class = Net::HTTP.singleton_class
		original_start = Net::HTTP.method(:start)

		http_class.send(:remove_method, :start)
		http_class.define_method(:start) do |*args, **kwargs, &block|
			raise OpenSSL::SSL::SSLError, "certificate verify failed"
		end

		begin
			error = assert_raises(WeatherClient::Error) do
				WeatherClient.fetch_forecast(50.85, 4.35)
			end

			assert_match "Could not retrieve forecast from 7timer", error.message
			assert_match "certificate verify failed", error.message
		ensure
			http_class.send(:remove_method, :start)
			http_class.define_method(:start, original_start)
		end
	end

end