# frozen_string_literal: true

require "spec_helper"
require "coelacanth/client/ferrum"

RSpec.describe Coelacanth::Client::Ferrum do
  let(:url) { "https://example.com" }
  let(:config) do
    instance_double(Coelacanth::Configure).tap do |cfg|
      allow(cfg).to receive(:read) do |key|
        {
          "remote_client.headers" => nil,
          "remote_client.ws_url" => "ws://example.test/devtools/browser/SECRET",
          "remote_client.timeout" => 5,
          "remote_client.wait_for_idle_timeout" => 5,
          "client" => "ferrum"
        }[key]
      end
    end
  end
  let(:browser) { instance_double(::Ferrum::Browser) }
  let(:network) { instance_double(::Ferrum::Network) }

  before do
    allow(Coelacanth).to receive(:config).and_return(config)
    allow(::Ferrum::Browser).to receive(:new).and_return(browser)
    allow(browser).to receive(:class).and_return(::Ferrum::Browser)
    allow(browser).to receive(:go_to)
    allow(browser).to receive(:network).and_return(network)
    allow(browser).to receive(:html).and_return("<html></html>")
    allow(network).to receive(:status).and_return(200)
    allow(network).to receive(:wait_idle!).and_return(nil)
  end

  after do
    allow(Coelacanth).to receive(:config).and_call_original
  end

  let(:client) { described_class.new(url) }

  describe "#initialize" do
    it "navigates using go_to" do
      described_class.new(url)

      expect(browser).to have_received(:go_to).with(url)
    end
  end

  describe "remote client options" do
    def build_config(settings)
      instance_double(Coelacanth::Configure).tap do |cfg|
        allow(cfg).to receive(:read) { |key| settings[key] }
      end
    end

    let(:ws_url) { "ws://example.test/devtools/browser/SECRET" }

    context "when Ferrum::Browser::Options supports protocol_timeout (ferrum < 0.22)" do
      before do
        allow(::Ferrum::Browser::Options).to receive(:method_defined?).with(:protocol_timeout).and_return(true)
      end

      it "falls back to timeout for protocol_timeout" do
        described_class.new(url, build_config("remote_client.ws_url" => ws_url, "remote_client.timeout" => 120))

        expect(::Ferrum::Browser).to have_received(:new).with(ws_url: ws_url, timeout: 120, protocol_timeout: 120)
      end

      it "passes timeout and protocol_timeout separately when both are set" do
        described_class.new(
          url,
          build_config(
            "remote_client.ws_url" => ws_url,
            "remote_client.timeout" => 120,
            "remote_client.protocol_timeout" => 30
          )
        )

        expect(::Ferrum::Browser).to have_received(:new).with(ws_url: ws_url, timeout: 120, protocol_timeout: 30)
      end

      it "passes neither when both are unset" do
        described_class.new(url, build_config("remote_client.ws_url" => ws_url))

        expect(::Ferrum::Browser).to have_received(:new).with(ws_url: ws_url)
      end
    end

    context "when Ferrum::Browser::Options does not support protocol_timeout (ferrum >= 0.22)" do
      before do
        allow(::Ferrum::Browser::Options).to receive(:method_defined?).with(:protocol_timeout).and_return(false)
      end

      it "omits protocol_timeout even when timeout and protocol_timeout are configured" do
        described_class.new(
          url,
          build_config(
            "remote_client.ws_url" => ws_url,
            "remote_client.timeout" => 120,
            "remote_client.protocol_timeout" => 30
          )
        )

        expect(::Ferrum::Browser).to have_received(:new).with(ws_url: ws_url, timeout: 120)
      end

      it "passes only ws_url when timeout is unset" do
        described_class.new(url, build_config("remote_client.ws_url" => ws_url, "remote_client.protocol_timeout" => 30))

        expect(::Ferrum::Browser).to have_received(:new).with(ws_url: ws_url)
      end
    end
  end

  describe "#get_response" do
    it "reads page HTML with html and waits with wait_idle! on ferrum >= 0.22" do
      expect(network).to receive(:wait_idle!).with(timeout: 5)
      expect(browser).to receive(:html).and_return("<html><body>v22</body></html>")

      expect(client.get_response).to eq("<html><body>v22</body></html>")
    end

    it "falls back to body and wait_for_idle! on ferrum < 0.22" do
      legacy_network = double("LegacyFerrumNetwork", status: 200)
      legacy_browser = double("LegacyFerrumBrowser", class: ::Ferrum::Browser, network: legacy_network)
      allow(legacy_browser).to receive(:go_to)
      allow(::Ferrum::Browser).to receive(:new).and_return(legacy_browser)

      expect(legacy_network).to receive(:wait_for_idle!).with(timeout: 5)
      expect(legacy_browser).to receive(:body).and_return("<html><body>v20</body></html>")

      expect(described_class.new(url).get_response).to eq("<html><body>v20</body></html>")
    end

    it "uses DEFAULT_WAIT_FOR_IDLE_TIMEOUT when wait_for_idle_timeout is unset" do
      cfg = instance_double(Coelacanth::Configure)
      allow(cfg).to receive(:read) { |key| { "remote_client.ws_url" => "ws://example.test" }[key] }

      expect(network).to receive(:wait_idle!).with(timeout: described_class::DEFAULT_WAIT_FOR_IDLE_TIMEOUT)

      expect(described_class.new(url, cfg).get_response).to eq("<html></html>")
    end

    it "returns the response body even when wait_idle! times out" do
      expect(network).to receive(:wait_idle!).with(timeout: 5).and_raise(::Ferrum::TimeoutError)

      expect(client.get_response).to eq("<html></html>")
    end

    it "returns the response body even when wait_for_idle! times out" do
      legacy_network = double("LegacyFerrumNetwork", status: 200)
      legacy_browser = double(
        "LegacyFerrumBrowser",
        class: ::Ferrum::Browser,
        network: legacy_network,
        body: "<html></html>"
      )
      allow(legacy_browser).to receive(:go_to)
      allow(::Ferrum::Browser).to receive(:new).and_return(legacy_browser)
      expect(legacy_network).to receive(:wait_for_idle!).with(timeout: 5).and_raise(::Ferrum::TimeoutError)

      expect(described_class.new(url).get_response).to eq("<html></html>")
    end

    it "raises an error with sanitized remote client information" do
      allow(network).to receive(:wait_idle!).and_raise(StandardError, "wait failed")

      expect { client.get_response }.to raise_error(RuntimeError) do |error|
        expect(error.message).to include("RemoteClient: Ferrum::Browser")
        expect(error.message).to include("object_id=")
        expect(error.message).not_to include("#<")
        expect(error.message).not_to include("SECRET")
      end
    end
  end

  describe "#get_screenshot" do
    it "still captures a screenshot when waiting for idle times out" do
      expect(network).to receive(:wait_idle!).with(timeout: 5).and_raise(::Ferrum::TimeoutError)

      tempfile = instance_double(Tempfile, path: "/tmp/screenshot.png")
      allow(Tempfile).to receive(:new).and_return(tempfile)
      allow(File).to receive(:read).with("/tmp/screenshot.png").and_return("image-bytes")
      allow(tempfile).to receive(:close)
      allow(browser).to receive(:screenshot)

      expect(client.get_screenshot).to eq("image-bytes")
    end

    it "raises an error with sanitized remote client information" do
      allow(network).to receive(:wait_idle!).and_raise(StandardError, "wait failed")

      expect { client.get_screenshot }.to raise_error(RuntimeError) do |error|
        expect(error.message).to include("RemoteClient: Ferrum::Browser")
        expect(error.message).to include("object_id=")
        expect(error.message).not_to include("#<")
        expect(error.message).not_to include("SECRET")
      end
    end
  end

  describe "#get_pdf" do
    it "returns PDF data after waiting for network idle" do
      expect(network).to receive(:wait_idle!).with(timeout: 5)
      expect(browser).to receive(:pdf).with(encoding: :binary).and_return("%PDF data")

      expect(client.get_pdf).to eq("%PDF data")
    end

    it "raises an error with sanitized remote client information" do
      allow(browser).to receive(:pdf).and_raise(StandardError, "pdf failed")

      expect { client.get_pdf }.to raise_error(RuntimeError) do |error|
        expect(error.message).to include("RemoteClient: Ferrum::Browser")
        expect(error.message).to include("object_id=")
        expect(error.message).not_to include("#<")
        expect(error.message).not_to include("SECRET")
      end
    end
  end
end
