# frozen_string_literal: true

require "ferrum"
# Ferrum 0.19 and earlier do not load Ferrum::VERSION from "ferrum".
require "ferrum/version"
require "tempfile"

module Coelacanth::Client
  # Coelacanth::Client
  class Ferrum < Coelacanth::Client::Base
    def initialize(url, config = Coelacanth.config)
      super(url, config)
      remote_client.go_to(url)
    end

    def get_response(url = nil)
      @status_code = remote_client.network.status
      wait_for_network_idle
      page_html
    rescue => e
      raise sanitized_remote_client_error(e)
    end

    def get_screenshot
      tempfile = Tempfile.new
      wait_for_network_idle
      remote_client.screenshot(path: tempfile.path, format: "png")
      File.read(tempfile.path)
    rescue StandardError => e
      raise sanitized_remote_client_error(e)
    ensure
      tempfile&.close!
    end

    def get_pdf
      wait_for_network_idle
      remote_client.pdf(encoding: :binary)
    rescue => e
      raise sanitized_remote_client_error(e)
    end

    private

    def page_html
      return remote_client.html if remote_client.respond_to?(:html)

      remote_client.body
    end

    def sanitized_remote_client_error(error)
      "#{error.class}: #{error.message} RemoteClient: #{sanitized_remote_client_identifier}"
    end

    def sanitized_remote_client_identifier
      return "nil" unless @remote_client

      "#{@remote_client.class.name}(object_id=#{@remote_client.object_id})"
    end

    def wait_for_network_idle
      network = remote_client.network
      timeout = wait_for_idle_timeout

      if network.respond_to?(:wait_idle!)
        network.wait_idle!(timeout: timeout)
      else
        network.wait_for_idle!(timeout: timeout)
      end
    rescue ::Ferrum::TimeoutError
      nil
    end

    def wait_for_idle_timeout
      timeout = @config.read("remote_client.wait_for_idle_timeout")
      return timeout if timeout

      DEFAULT_WAIT_FOR_IDLE_TIMEOUT
    end

    DEFAULT_WAIT_FOR_IDLE_TIMEOUT = 5

    def remote_client
      return @remote_client if @remote_client

      headers = @config.read("remote_client.headers")

      @remote_client = ::Ferrum::Browser.new(**remote_client_options)

      @remote_client.page.headers.set(headers) if headers && headers.any?

      @remote_client
    end

    PROTOCOL_TIMEOUT_MIN_VERSION = Gem::Version.new("0.18")
    PROTOCOL_TIMEOUT_MAX_VERSION = Gem::Version.new("0.21")

    # timeout: overall command timeout (remote_client.wait_for_idle_timeout, default 5s, bounds the network idle wait;
    #   on ferrum >= 0.21, screenshot and pdf default to a 60s render timeout unless overridden per call).
    # protocol_timeout: effective on ferrum 0.18–0.20 only (defaults to timeout when omitted). On ferrum >= 0.21,
    #   internal protocol commands use a fixed 5s wait (deprecated and ignored in 0.21, removed in 0.22).
    def remote_client_options
      options = { ws_url: @config.read("remote_client.ws_url") }
      timeout = @config.read("remote_client.timeout")
      protocol_timeout = @config.read("remote_client.protocol_timeout") || timeout

      options[:timeout] = timeout if timeout
      options[:protocol_timeout] = protocol_timeout if protocol_timeout && supports_protocol_timeout?
      options
    end

    def supports_protocol_timeout?
      version = Gem::Version.new(::Ferrum::VERSION)
      version >= PROTOCOL_TIMEOUT_MIN_VERSION && version < PROTOCOL_TIMEOUT_MAX_VERSION
    end
  end
end
