# frozen_string_literal: true

require "yaml"

RSpec.describe "main workflow" do
  subject(:workflow) { YAML.safe_load_file(".github/workflows/main.yml") }

  let(:jobs) { workflow.fetch("jobs") }

  it "parses" do
    expect(workflow).to be_a(Hash)
  end

  it "grants every job only read access to repository contents" do
    expect(jobs.keys).to include("build", "devcontainer")

    jobs.each do |name, job|
      expect(job["permissions"]).to eq({ "contents" => "read" }),
                                    "expected job #{name.inspect} to grant only contents: read"
    end
  end

  it "disables credential persistence on every checkout step" do
    jobs.each do |name, job|
      checkout_steps = job.fetch("steps").select { |step| step["uses"].to_s.start_with?("actions/checkout@") }

      expect(checkout_steps).not_to be_empty, "expected job #{name.inspect} to have a checkout step"
      checkout_steps.each do |step|
        expect(step.dig("with", "persist-credentials")).to(
          be(false),
          "expected checkout in #{name.inspect} to disable credential persistence"
        )
      end
    end
  end
end
