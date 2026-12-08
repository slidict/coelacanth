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
  let(:html_method) { ::Ferrum::Browser.method_defined?(:html) ? :html : :body }
  let(:wait_idle_method) { ::Ferrum::Network.method_defined?(:wait_idle!) ? :wait_idle! : :wait_for_idle! }

  before do
    allow(Coelacanth).to receive(:config).and_return(config)
    allow(::Ferrum::Browser).to receive(:new).and_return(browser)
    allow(browser).to receive(:class).and_return(::Ferrum::Browser)
    allow(browser).to receive(:go_to)
    allow(browser).to receive(:network).and_return(network)
    allow(browser).to receive(html_method).and_return("<html></html>")
    allow(network).to receive(:status).and_return(200)
    allow(network).to receive(wait_idle_method).and_return(nil)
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

    context "when Ferrum supports protocol_timeout (ferrum 0.18–0.20)" do
      before do
        stub_const("Ferrum::VERSION", "0.20.2")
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

    context "when Ferrum deprecates or removes protocol_timeout (ferrum >= 0.21)" do
      %w[0.21.0 0.22.0].each do |version|
        it "omits protocol_timeout on ferrum #{version} even when configured" do
          stub_const("Ferrum::VERSION", version)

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
      end

      it "passes only ws_url when timeout is unset" do
        stub_const("Ferrum::VERSION", "0.22.0")

        described_class.new(url, build_config("remote_client.ws_url" => ws_url, "remote_client.protocol_timeout" => 30))

        expect(::Ferrum::Browser).to have_received(:new).with(ws_url: ws_url)
      end
    end

    context "when Ferrum predates protocol_timeout (ferrum < 0.18)" do
      it "omits protocol_timeout" do
        stub_const("Ferrum::VERSION", "0.17.2")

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
    end
  end

  describe "#get_response" do
    it "reads page HTML with html and waits with wait_idle! on ferrum >= 0.21" do
      modern_network = double("ModernFerrumNetwork", status: 200)
      modern_browser = double("ModernFerrumBrowser", class: ::Ferrum::Browser, network: modern_network)
      allow(modern_browser).to receive(:go_to)
      allow(::Ferrum::Browser).to receive(:new).and_return(modern_browser)

      expect(modern_network).to receive(:wait_idle!).with(timeout: 5)
      expect(modern_browser).to receive(:html).and_return("<html><body>v21+</body></html>")

      expect(described_class.new(url).get_response).to eq("<html><body>v21+</body></html>")
    end

    it "falls back to body and wait_for_idle! on ferrum < 0.21" do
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

      expect(network).to receive(wait_idle_method).with(timeout: described_class::DEFAULT_WAIT_FOR_IDLE_TIMEOUT)

      expect(described_class.new(url, cfg).get_response).to eq("<html></html>")
    end

    it "returns the response body even when wait_idle! times out" do
      modern_network = double("ModernFerrumNetwork", status: 200)
      modern_browser = double(
        "ModernFerrumBrowser",
        class: ::Ferrum::Browser,
        network: modern_network,
        html: "<html></html>"
      )
      allow(modern_browser).to receive(:go_to)
      allow(::Ferrum::Browser).to receive(:new).and_return(modern_browser)
      expect(modern_network).to receive(:wait_idle!).with(timeout: 5).and_raise(::Ferrum::TimeoutError)

      expect(described_class.new(url).get_response).to eq("<html></html>")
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
      allow(network).to receive(wait_idle_method).and_raise(StandardError, "wait failed")

      expect { client.get_response }.to raise_error(RuntimeError) do |error|
        expect(error.message).to include("RemoteClient: Ferrum::Browser")
        expect(error.message).to include("object_id=")
        expect(error.message).not_to include("#<")
        expect(error.message).not_to include("SECRET")
      end
    end
  end

  describe "#get_screenshot" do
    it "captures a screenshot and closes and unlinks the temp file on success" do
      tempfile = instance_double(Tempfile, path: "/tmp/screenshot.png")
      allow(Tempfile).to receive(:new).and_return(tempfile)
      allow(File).to receive(:read).with("/tmp/screenshot.png").and_return("image-bytes")
      allow(browser).to receive(:screenshot)
      expect(tempfile).to receive(:close!)

      expect(client.get_screenshot).to eq("image-bytes")
    end

    it "still captures a screenshot when waiting for idle times out" do
      expect(network).to receive(wait_idle_method).with(timeout: 5).and_raise(::Ferrum::TimeoutError)

      tempfile = instance_double(Tempfile, path: "/tmp/screenshot.png")
      allow(Tempfile).to receive(:new).and_return(tempfile)
      allow(File).to receive(:read).with("/tmp/screenshot.png").and_return("image-bytes")
      allow(browser).to receive(:screenshot)
      expect(tempfile).to receive(:close!)

      expect(client.get_screenshot).to eq("image-bytes")
    end

    it "raises a sanitized error without failing on nil when Tempfile.new raises" do
      allow(Tempfile).to receive(:new).and_raise(Errno::ENOSPC, "no space left")

      expect { client.get_screenshot }.to raise_error(RuntimeError) do |error|
        expect(error.message).to include("Errno::ENOSPC")
        expect(error.message).to include("RemoteClient: Ferrum::Browser")
        expect(error.message).not_to include("SECRET")
      end
    end

    it "closes and unlinks the temp file and raises a sanitized error when capture fails" do
      tempfile = instance_double(Tempfile, path: "/tmp/screenshot.png")
      allow(Tempfile).to receive(:new).and_return(tempfile)
      allow(network).to receive(wait_idle_method).and_raise(StandardError, "wait failed")
      expect(tempfile).to receive(:close!)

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
      expect(network).to receive(wait_idle_method).with(timeout: 5)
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
