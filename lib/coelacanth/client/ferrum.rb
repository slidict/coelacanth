# frozen_string_literal: true

require "ferrum"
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
    rescue => e
      tempfile.close
      raise sanitized_remote_client_error(e)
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

    # timeout: overall command timeout (navigation, DOM queries, JS evaluation; the network idle wait uses
    #   remote_client.wait_for_idle_timeout, default 5s;
    #   in ferrum >= 0.22, screenshot and pdf default to Ferrum::Page::Screenshot::DEFAULT_RENDER_TIMEOUT = 60s
    #   unless a per-call timeout is given).
    # protocol_timeout: supported in ferrum < 0.22 (falls back to timeout). Removed in ferrum 0.22, where target
    #   attach (Target.attachToTarget), target discovery/auto-attach (Target.setDiscoverTargets,
    #   Target.setAutoAttach, Target.getBrowserContexts, Target.getTargets), and background silent detach
    #   (Runtime.runIfWaitingForDebugger, Target.detachFromTarget) use the fixed 5s Ferrum::Client::PROTOCOL_TIMEOUT.
    def remote_client_options
      options = { ws_url: @config.read("remote_client.ws_url") }
      timeout = @config.read("remote_client.timeout")
      protocol_timeout = @config.read("remote_client.protocol_timeout") || timeout

      options[:timeout] = timeout if timeout
      options[:protocol_timeout] = protocol_timeout if protocol_timeout && supports_protocol_timeout?
      options
    end

    def supports_protocol_timeout?
      ::Ferrum::Browser::Options.method_defined?(:protocol_timeout)
    end
  end
end
