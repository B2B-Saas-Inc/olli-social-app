# frozen_string_literal: true

require "rails_helper"
require "yaml"
require "json"
require "net/http"
require "uri"

RSpec.describe "OpenAPI Specification", type: :request do
  let(:spec_path) { Rails.root.join("docs", "openapi.yaml") }
  let(:spec) { YAML.safe_load(File.read(spec_path), permitted_classes: [Date, Time]) }

  describe "spec file" do
    it "exists at docs/openapi.yaml" do
      expect(File.exist?(spec_path)).to be(true), "OpenAPI spec not found at #{spec_path}"
    end

    it "is valid YAML" do
      expect { YAML.safe_load(File.read(spec_path), permitted_classes: [Date, Time]) }.not_to raise_error
    end
  end

  describe "OpenAPI 3.x structure" do
    it "declares openapi version 3.x" do
      expect(spec["openapi"]).to match(/\A3\.\d+\.\d+\z/)
    end

    it "has required info fields" do
      expect(spec["info"]).to include("title", "version")
      expect(spec["info"]["title"]).to be_a(String)
      expect(spec["info"]["version"]).to be_a(String)
    end

    it "has at least one server" do
      expect(spec["servers"]).to be_an(Array)
      expect(spec["servers"].length).to be >= 1
    end

    it "has paths defined" do
      expect(spec["paths"]).to be_a(Hash)
      expect(spec["paths"].keys.length).to be > 0
    end

    it "has components with schemas" do
      expect(spec.dig("components", "schemas")).to be_a(Hash)
      expect(spec["components"]["schemas"].keys.length).to be > 0
    end

    it "has security schemes defined" do
      schemes = spec.dig("components", "securitySchemes")
      expect(schemes).to be_a(Hash)
      expect(schemes).to include("bearerAuth")
    end

    it "has tags defined" do
      expect(spec["tags"]).to be_an(Array)
      expect(spec["tags"].length).to be > 0
      spec["tags"].each do |tag|
        expect(tag).to include("name")
      end
    end
  end

  describe "path validity" do
    it "every path starts with / " do
      spec["paths"].each_key do |path|
        expect(path).to start_with("/"), "Path '#{path}' does not start with /"
      end
    end

    it "every operation has an operationId" do
      spec["paths"].each do |path, methods|
        methods.each do |method, operation|
          next unless %w[get post put patch delete].include?(method)
          expect(operation["operationId"]).to be_a(String),
            "Missing operationId for #{method.upcase} #{path}"
        end
      end
    end

    it "every operation has at least one response" do
      spec["paths"].each do |path, methods|
        methods.each do |method, operation|
          next unless %w[get post put patch delete].include?(method)
          expect(operation["responses"]).to be_a(Hash),
            "Missing responses for #{method.upcase} #{path}"
          expect(operation["responses"].keys.length).to be > 0,
            "Empty responses for #{method.upcase} #{path}"
        end
      end
    end

    it "every operation has at least one tag" do
      spec["paths"].each do |path, methods|
        methods.each do |method, operation|
          next unless %w[get post put patch delete].include?(method)
          expect(operation["tags"]).to be_an(Array),
            "Missing tags for #{method.upcase} #{path}"
          expect(operation["tags"].length).to be > 0,
            "Empty tags for #{method.upcase} #{path}"
        end
      end
    end

    it "all $ref references resolve to existing components" do
      refs = extract_refs(spec)
      refs.each do |ref|
        parts = ref.split("/").drop(1) # drop leading #
        resolved = spec
        parts.each do |part|
          expect(resolved).to be_a(Hash),
            "Cannot resolve $ref '#{ref}' — '#{part}' not found"
          resolved = resolved[part]
        end
        expect(resolved).not_to be_nil, "Unresolved $ref: #{ref}"
      end
    end
  end

  describe "does not expose admin endpoints" do
    it "has no paths containing /admin/" do
      admin_paths = spec["paths"].keys.select { |p| p.include?("/admin/") }
      expect(admin_paths).to be_empty,
        "Admin endpoints should not be in the public OpenAPI spec: #{admin_paths}"
    end

    it "has no paths containing /webhooks/" do
      webhook_paths = spec["paths"].keys.select { |p| p.include?("/webhooks/") }
      expect(webhook_paths).to be_empty,
        "Webhook endpoints should not be in the public OpenAPI spec: #{webhook_paths}"
    end
  end

  describe "Compose AI endpoint contracts" do
    let(:ai_base) { "/v1/workspaces/{workspace_id}/ai" }

    it "defines POST /ai/generate with required fields" do
      op = spec.dig("paths", "#{ai_base}/generate", "post")
      expect(op).not_to be_nil, "POST #{ai_base}/generate not found"
      expect(op["operationId"]).to eq("aiGenerate")

      # Check request body has topic field
      props = op.dig("requestBody", "content", "application/json", "schema", "properties")
      expect(props).to include("topic")

      # Check response has content and tokens_used
      resp_schema = resolve_schema(op.dig("responses", "200", "content", "application/json", "schema"))
      expect(resp_schema["properties"]).to include("content", "tokens_used")
    end

    it "defines POST /ai/improve with required fields" do
      op = spec.dig("paths", "#{ai_base}/improve", "post")
      expect(op).not_to be_nil, "POST #{ai_base}/improve not found"
      expect(op["operationId"]).to eq("aiImprove")

      props = op.dig("requestBody", "content", "application/json", "schema", "properties")
      expect(props).to include("content")

      resp_schema = resolve_schema(op.dig("responses", "200", "content", "application/json", "schema"))
      expect(resp_schema["properties"]).to include("content", "tokens_used")
    end

    it "defines POST /ai/variations with correct response" do
      op = spec.dig("paths", "#{ai_base}/variations", "post")
      expect(op).not_to be_nil, "POST #{ai_base}/variations not found"
      expect(op["operationId"]).to eq("aiVariations")

      props = op.dig("requestBody", "content", "application/json", "schema", "properties")
      expect(props).to include("content")

      resp_schema = resolve_schema(op.dig("responses", "200", "content", "application/json", "schema"))
      expect(resp_schema["properties"]).to include("variations", "tokens_used")
    end

    it "defines POST /ai/hashtags with correct response" do
      op = spec.dig("paths", "#{ai_base}/hashtags", "post")
      expect(op).not_to be_nil, "POST #{ai_base}/hashtags not found"

      resp_schema = resolve_schema(op.dig("responses", "200", "content", "application/json", "schema"))
      expect(resp_schema["properties"]).to include("hashtags", "tokens_used")
    end

    it "defines POST /ai/analyze with correct response" do
      op = spec.dig("paths", "#{ai_base}/analyze", "post")
      expect(op).not_to be_nil, "POST #{ai_base}/analyze not found"

      resp_schema = resolve_schema(op.dig("responses", "200", "content", "application/json", "schema"))
      expect(resp_schema["properties"]).to include("analysis", "tokens_used")
    end

    it "defines GET /ai/usage" do
      op = spec.dig("paths", "#{ai_base}/usage", "get")
      expect(op).not_to be_nil, "GET #{ai_base}/usage not found"
      expect(op["operationId"]).to eq("aiUsage")
    end

    it "defines POST /ai/campaign_generate with campaign_id" do
      op = spec.dig("paths", "#{ai_base}/campaign_generate", "post")
      expect(op).not_to be_nil, "POST #{ai_base}/campaign_generate not found"

      props = op.dig("requestBody", "content", "application/json", "schema", "properties")
      expect(props).to include("campaign_id")
    end

    it "all AI endpoints require workspace_id parameter" do
      ai_paths = spec["paths"].select { |p, _| p.include?("/ai/") }
      ai_paths.each do |path, methods|
        methods.each do |method, operation|
          next unless %w[get post].include?(method)
          param_names = (operation["parameters"] || []).map { |p| p["name"] || resolve_param(p)&.dig("name") }
          has_workspace = param_names.include?("workspace_id") ||
                          path.include?("{workspace_id}")
          expect(has_workspace).to be(true),
            "#{method.upcase} #{path} missing workspace_id parameter"
        end
      end
    end
  end

  describe "priority endpoint coverage" do
    it "covers auth endpoints" do
      expect(spec["paths"]).to include("/v1/auth/sign_in", "/v1/auth/sign_out", "/v1/auth/sign_up")
    end

    it "covers workspace endpoints" do
      expect(spec["paths"]).to include(
        "/v1/workspaces",
        "/v1/workspaces/{workspace_id}"
      )
    end

    it "covers draft endpoints including publish and schedule" do
      expect(spec["paths"]).to include(
        "/v1/workspaces/{workspace_id}/drafts",
        "/v1/workspaces/{workspace_id}/drafts/{id}",
        "/v1/workspaces/{workspace_id}/drafts/{id}/publish_now",
        "/v1/workspaces/{workspace_id}/drafts/{id}/schedule"
      )
    end

    it "covers campaign endpoints" do
      expect(spec["paths"]).to include(
        "/v1/workspaces/{workspace_id}/campaigns",
        "/v1/workspaces/{workspace_id}/campaigns/{id}"
      )
    end

    it "covers integration endpoints" do
      expect(spec["paths"]).to include(
        "/v1/workspaces/{workspace_id}/integrations"
      )
    end

    it "covers health endpoint" do
      expect(spec["paths"]).to include("/health")
    end
  end

  private

  # Recursively extract all $ref strings from the spec
  def extract_refs(obj, refs = [])
    case obj
    when Hash
      if obj.key?("$ref")
        refs << obj["$ref"]
      else
        obj.each_value { |v| extract_refs(v, refs) }
      end
    when Array
      obj.each { |v| extract_refs(v, refs) }
    end
    refs
  end

  # Resolve a schema, following $ref if present
  def resolve_schema(schema)
    return schema unless schema.is_a?(Hash) && schema.key?("$ref")
    parts = schema["$ref"].split("/").drop(1)
    resolved = spec
    parts.each { |part| resolved = resolved[part] }
    resolved
  end

  # Resolve a parameter $ref
  def resolve_param(param)
    return param unless param.is_a?(Hash) && param.key?("$ref")
    parts = param["$ref"].split("/").drop(1)
    resolved = spec
    parts.each { |part| resolved = resolved[part] }
    resolved
  end
end
