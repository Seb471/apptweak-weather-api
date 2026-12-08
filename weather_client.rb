require "net/http"
require "json"
require "uri"

module WeatherClient

  class Error < StandardError
  end
  
  def self.fetch_forecast(latitude, longitude)
    uri = URI("https://www.7timer.info/bin/astro.php")
    uri.query = URI.encode_www_form({
      lon: longitude,
      lat: latitude,
      ac: 0,
      unit: "metric",
      output: "json",
      tzshift: 0
    })

    begin
      response = Net::HTTP.start(
        uri.hostname,
        uri.port,
        use_ssl: uri.scheme == "https",
        open_timeout: 5,
        read_timeout: 10
      ) do |http|
        http.get(uri.request_uri)
      end
    rescue SocketError, SystemCallError, IOError, Net::OpenTimeout, Net::ReadTimeout, Net::HTTPError, OpenSSL::SSL::SSLError => error
      raise Error, "Could not retrieve forecast from 7timer: #{error.message}"
    end

    unless response.is_a?(Net::HTTPSuccess)
      raise Error, "7timer returned HTTP #{response.code}"
    end

    begin
      data = JSON.parse(response.body)
    rescue JSON::ParserError => error
      raise Error, "7timer returned invalid JSON: #{error.message}"
    end

    unless data.is_a?(Hash) &&
        data["product"] == "astro" &&
        data["init"].is_a?(String) &&
        data["dataseries"].is_a?(Array)
      raise Error, "Invalid response structure from 7timer"
    end

    data
  end

end