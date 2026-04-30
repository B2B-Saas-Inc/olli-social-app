# frozen_string_literal: true

namespace :schema do
  desc "Detect schema drift: migrations newer than db/schema.rb"
  task drift: :environment do
    schema_path = Rails.root.join("db/schema.rb")
    unless File.exist?(schema_path)
      abort "ERROR: db/schema.rb not found"
    end

    schema_content = File.read(schema_path)
    schema_version_match = schema_content.match(/\.define\(version:\s*(\d[\d_]*)\)/)
    unless schema_version_match
      abort "ERROR: Could not parse version from db/schema.rb"
    end

    schema_version = schema_version_match[1].delete("_")
    puts "Schema version: #{schema_version}"

    migration_dir = Rails.root.join("db/migrate")
    drifted = Dir.glob(migration_dir.join("*.rb")).select do |f|
      timestamp = File.basename(f).match(/^(\d+)_/)&.captures&.first
      timestamp && timestamp > schema_version
    end.sort

    if drifted.any?
      puts "\nWARNING: #{drifted.size} migration(s) newer than schema.rb:"
      drifted.each { |f| puts "  - #{File.basename(f)}" }
      puts "\nRun `bin/rails db:migrate` then commit the updated db/schema.rb"
      exit 1
    else
      puts "OK: db/schema.rb is up to date with all migrations."
    end
  end

  desc "Validate model column references against db/schema.rb"
  task validate_columns: :environment do
    schema_path = Rails.root.join("db/schema.rb")
    schema_content = File.read(schema_path)

    # Parse tables and their columns from schema.rb
    tables = {}
    current_table = nil
    schema_content.each_line do |line|
      if (m = line.match(/create_table\s+"(\w+)"/))
        current_table = m[1]
        tables[current_table] = Set.new(%w[id created_at updated_at])
      elsif current_table && (m = line.match(/t\.\w+\s+"(\w+)"/))
        tables[current_table] << m[1]
      elsif current_table && line.strip == "end"
        current_table = nil
      end
    end

    # Check each model's enum/scope/validation column references
    errors = []
    model_dir = Rails.root.join("app/models")
    Dir.glob(model_dir.join("*.rb")).each do |model_file|
      content = File.read(model_file)
      model_name = File.basename(model_file, ".rb")

      # Infer table name (simple pluralization)
      table_name = model_name.pluralize
      next unless tables.key?(table_name)

      columns = tables[table_name]

      # Check enum declarations: enum :column_name, ...
      content.scan(/enum\s+:(\w+)/).flatten.each do |col|
        unless columns.include?(col)
          errors << "#{model_file}: enum :#{col} references missing column '#{col}' in table '#{table_name}'"
        end
      end

      # Check scope references to columns: where(column_name: ...) or where("column_name ...")
      content.scan(/scope\s+:\w+.*?where\((\w+):/).flatten.each do |col|
        unless columns.include?(col)
          errors << "#{model_file}: scope references missing column '#{col}' in table '#{table_name}'"
        end
      end
    end

    if errors.any?
      puts "ERROR: #{errors.size} column reference issue(s) found:"
      errors.each { |e| puts "  - #{e}" }
      exit 1
    else
      puts "OK: All model column references match schema.rb."
    end
  end
end
