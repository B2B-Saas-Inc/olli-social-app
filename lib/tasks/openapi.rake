# frozen_string_literal: true

namespace :openapi do
  desc "Validate the OpenAPI specification at docs/openapi.yaml"
  task validate: :environment do
    require "yaml"

    spec_path = Rails.root.join("docs", "openapi.yaml")

    unless File.exist?(spec_path)
      abort "ERROR: OpenAPI spec not found at #{spec_path}"
    end

    puts "Validating #{spec_path}..."

    begin
      spec = YAML.safe_load(File.read(spec_path), permitted_classes: [Date, Time])
    rescue Psych::SyntaxError => e
      abort "ERROR: Invalid YAML — #{e.message}"
    end

    errors = []

    # Check required top-level keys
    %w[openapi info paths].each do |key|
      errors << "Missing required key: #{key}" unless spec.key?(key)
    end

    # Check OpenAPI version
    unless spec["openapi"]&.match?(/\A3\.\d+\.\d+\z/)
      errors << "Invalid or missing openapi version (expected 3.x.x, got #{spec['openapi']})"
    end

    # Check info
    %w[title version].each do |key|
      errors << "Missing info.#{key}" unless spec.dig("info", key)
    end

    # Check all $refs resolve
    check_refs(spec, spec, "", errors)

    # Check all operations have operationId and responses
    (spec["paths"] || {}).each do |path, methods|
      (methods || {}).each do |method, operation|
        next unless %w[get post put patch delete].include?(method)

        unless operation.is_a?(Hash)
          errors << "#{method.upcase} #{path}: operation is not a hash"
          next
        end

        errors << "#{method.upcase} #{path}: missing operationId" unless operation["operationId"]
        errors << "#{method.upcase} #{path}: missing responses" unless operation["responses"].is_a?(Hash)
        errors << "#{method.upcase} #{path}: missing tags" unless operation["tags"].is_a?(Array)
      end
    end

    if errors.any?
      puts "\nFAILED — #{errors.length} error(s):"
      errors.each { |e| puts "  - #{e}" }
      abort
    else
      path_count = spec["paths"]&.keys&.length || 0
      schema_count = spec.dig("components", "schemas")&.keys&.length || 0
      puts "PASSED — #{path_count} paths, #{schema_count} schemas, all $refs resolve."
    end
  end

  private

  def check_refs(root, obj, path, errors)
    case obj
    when Hash
      if obj.key?("$ref")
        ref = obj["$ref"]
        parts = ref.split("/").drop(1)
        resolved = root
        parts.each do |part|
          if resolved.is_a?(Hash) && resolved.key?(part)
            resolved = resolved[part]
          else
            errors << "Unresolved $ref '#{ref}' at #{path}"
            break
          end
        end
      else
        obj.each { |k, v| check_refs(root, v, "#{path}/#{k}", errors) }
      end
    when Array
      obj.each_with_index { |v, i| check_refs(root, v, "#{path}[#{i}]", errors) }
    end
  end
end
