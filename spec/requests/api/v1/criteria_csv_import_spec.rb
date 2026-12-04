# frozen_string_literal: true

require "rails_helper"
require "tempfile"

RSpec.describe "Importing industries and ICPs from CSV", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:header) { "name,description,key,value\n" }
  let(:good_row) { "Globex,Makes things,size,large\n" }
  let(:invalid_utf8) { "Invalid byte sequence (the file must be UTF-8 text)" }

  def import(resource, contents)
    Tempfile.create(["import", ".csv"], binmode: true) do |file|
      file.write(contents)
      file.close
      post_import(resource, Rack::Test::UploadedFile.new(file.path, "text/csv"))
    end
  end

  def post_import(resource, file)
    post "/v1/workspaces/#{workspace.slug}/#{resource}/import", params: { file: file }, headers: auth_headers_for(user)
  end

  def expect_refusal(line:, reason: "Unexpected null byte (the file must be UTF-8 text)")
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq(
      "error" => { "code" => "422", "message" => "Invalid CSV: #{reason} in line #{line}." }
    )
  end

  { "industries" => Industry, "icps" => ICP }.each do |resource, model|
    describe "POST /v1/workspaces/:workspace_id/#{resource}/import" do
      it "imports one record for each name, with its criteria" do
        import(resource, "#{header}#{good_row}Globex,,region,emea\n")

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to eq("imported" => 1, "errors" => [])
        expect(model.pluck(:name, :description, :criteria))
          .to eq([["Globex", "Makes things", { "size" => "large", "region" => "emea" }]])
      end

      {
        "a name" => "Ac\u0000me,Makes things,size,large",
        "a description" => "Acme,Makes\u0000things,size,large",
        "a criterion key" => "Acme,Makes things,si\u0000ze,large",
        "a criterion value" => "Acme,Makes things,size,lar\u0000ge",
        # Ruby's strip removes this one, so it used to be imported.
        "the end of a value" => "Acme,Makes things,size,large\u0000",
        "a column that is not imported" => "Acme,Makes things,size,large,no\u0000te"
      }.each do |place, row|
        it "refuses a null byte in #{place} and imports none of the file" do
          expect { import(resource, "#{header}#{good_row}#{row}\n") }.not_to change(model, :count)

          expect_refusal(line: 3)
        end
      end

      it "refuses a null byte in the header" do
        expect { import(resource, "name,descrip\u0000tion\nAcme,Makes things\n") }.not_to change(model, :count)

        expect_refusal(line: 1)
      end

      # These used to answer 200 with nothing imported and no errors.
      %w[UTF-16LE UTF-16BE].each do |encoding|
        it "refuses a #{encoding} file with a byte order mark" do
          expect { import(resource, "﻿#{header}#{good_row}".encode(encoding).b) }.not_to change(model, :count)

          expect_refusal(line: 1)
        end

        it "refuses a #{encoding} file without a byte order mark" do
          expect { import(resource, "#{header}#{good_row}".encode(encoding).b) }.not_to change(model, :count)

          expect_refusal(line: 1)
        end
      end

      it "imports UTF-8 text beyond ASCII, in criterion keys too" do
        import(resource, "#{header}Zoë Ångström,Fabrique des crêpes,sïze,très grand\nZoë Ångström,,地域,東京 🗼\n")

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to eq("imported" => 1, "errors" => [])
        expect(model.pluck(:name, :description, :criteria))
          .to eq([["Zoë Ångström", "Fabrique des crêpes", { "sïze" => "très grand", "地域" => "東京 🗼" }]])
      end

      # Excel's "CSV UTF-8". These used to answer 200 with nothing imported.
      {
        "plain" => "name,description,key,value",
        "quoted" => "\"name\",\"description\",\"key\",\"value\""
      }.each do |style, bom_header|
        it "imports a UTF-8 file with a byte order mark and a #{style} header" do
          import(resource, "\uFEFF#{bom_header}\r\nCrème,Brûlée,size,large\r\n")

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body).to eq("imported" => 1, "errors" => [])
          expect(model.pluck(:name, :description, :criteria))
            .to eq([["Crème", "Brûlée", { "size" => "large" }]])
        end
      end

      {
        "a name" => "Cr\u00E8me,Makes things,size,large",
        "a description" => "Acme,Br\u00FBl\u00E9e,size,large",
        "a criterion key" => "Acme,Makes things,s\u00EFze,large",
        "a criterion value" => "Acme,Makes things,size,tr\u00E8s",
        "a column that is not imported" => "Acme,Makes things,size,large,caf\u00E9"
      }.each do |place, row|
        it "refuses a Latin-1 file with a non-ASCII letter in #{place} and imports none of it" do
          contents = "#{header}#{good_row}#{row}\n".encode(Encoding::ISO_8859_1).b

          expect { import(resource, contents) }.not_to change(model, :count)

          expect_refusal(line: 3, reason: invalid_utf8)
        end
      end

      it "refuses a Latin-1 header" do
        contents = "name,description,cat\u00E9gorie\n#{good_row}".encode(Encoding::ISO_8859_1).b

        expect { import(resource, contents) }.not_to change(model, :count)

        expect_refusal(line: 1, reason: invalid_utf8)
      end

      it "refuses invalid bytes after a UTF-8 byte order mark" do
        contents = "\uFEFF#{header}#{good_row}".b + "Acme,\xE9,size,large\n".b

        expect { import(resource, contents) }.not_to change(model, :count)

        expect_refusal(line: 3, reason: invalid_utf8)
      end

      {
        "a string" => "name,description\nAcme,Makes things\n",
        "a list" => ["Acme"],
        "an object" => { name: "Acme" }
      }.each do |shape, value|
        it "refuses a file parameter that is #{shape}" do
          expect { post_import(resource, value) }.not_to change(model, :count)

          expect_refusal(line: 1, reason: "The file parameter must be an uploaded file")
        end
      end

      it "still reports a file that is not well-formed CSV" do
        expect { import(resource, "#{header}\"Acme\n") }.not_to change(model, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body.dig("error", "message")).to start_with("Invalid CSV: Unclosed quoted field")
      end
    end
  end
end
