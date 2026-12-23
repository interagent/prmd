require_relative "../helpers"

require "json_pointer"

class InteragentRenderTest < Minitest::Test
  def test_render_for_valid_schema
    markdown = render

    assert_match(/An app in our PaaS ecosystem./, markdown)
  end

  def test_render_for_schema_with_property_defined_with_anyOf
    pointer("#/definitions/app").merge!({
      "properties" => {
        "version" => {
          "anyOf" => [
            { "type" => "string", "example" => "v10.9.rc1", "minLength" => 1 },
            { "type" => "number", "minimum" => 0 },
          ],
        },
      },
    })
    markdown = render
    assert_match(/version.*v10\.9\.rc1/, markdown)
  end

  def test_render_for_schema_with_property_defined_with_oneOf
    markdown = render

    assert_match(/\*\*options\/\[OPTION1\]\.type\*\*/, markdown)
    assert_match(/\*\*options\/\[OPTION2\]\.type\*\*/, markdown)
  end

  def test_render_for_toc
    schema = Prmd::Schema.new(data)
    template = File.expand_path(File.join(File.dirname(__FILE__), "..", "..", "lib", "prmd", "templates"))
    markdown = Prmd.render(schema, template: template, doc: { toc: true })

    assert_match(/^## The table of contents/, markdown)
    assert_match '<a href="#resource-app"', markdown
    assert_match '- <a href="#link-POST-app-/apps">POST /apps', markdown
    assert_match '<a name="link-POST-app-/apps"></a>', markdown
  end

  def test_render_for_example_as_an_array
    # matches -d '[{...}]' taking into account line breaks and spacing
    expression = /-d '\[[\s\n]+\{[\n\s]+"name": "EXAMPLE",[\n\s]+"value": "example"[\s\n]+\}[\n\s]+\]/
    markdown = render
    assert_match expression, markdown
  end

  def test_render_for_regex_patterns_with_pipes
    expression = /<pre>\^&lbrack;a-z\]\(\?:&lbrack;a&vert;b\]\)&ast;&lbrack;a-z]&ast;\$/
    markdown = render
    assert_match expression, markdown
  end

  def test_empty_response_defaults_to_no_content
    link = pointer("#/definitions/app/links/0")
    link["rel"] = "empty"
    link["method"] = "DELETE"

    response = render.split("#### Response Example", 2).last.split("</details>", 2).first
    assert_includes response, "HTTP/1.1 204 No Content"
    refute_includes response, "```json"
  end

  def test_explicit_response_example_overrides_empty_response_status
    link = pointer("#/definitions/app/links/0")
    link["rel"] = "empty"
    link["response_example"] = {
      "head" => "HTTP/1.1 202 Accepted",
      "body" => '{"status":"pending"}',
    }

    response = render.split("#### Response Example", 2).last.split("</details>", 2).first
    assert_includes response, "HTTP/1.1 202 Accepted"
    assert_includes response, '{"status":"pending"}'
  end

  def test_default_non_empty_statuses
    link = pointer("#/definitions/app/links/0")
    link["rel"] = "create"
    response = render.split("#### Response Example", 2).last.split("</details>", 2).first
    assert_includes response, "HTTP/1.1 201 Created"
    link["rel"] = "self"
    link["method"] = "GET"
    response = render.split("#### Response Example", 2).last.split("</details>", 2).first
    assert_includes response, "HTTP/1.1 200 OK"
  end

  def test_spacing_before_endpoint_sections
    pointer("#/definitions/app/links/0")["schema"] = {
      "properties" => { "name" => { "type" => "string" }, "count" => { "type" => "integer" } },
      "required" => ["name"],
    }

    markdown = render
    assert_match(/\|\n\n#### Optional Parameters/, markdown)
    assert_match(/\|\n\n#### Curl Example/, markdown)
    assert_match(/```\n\n#### Response Example/, markdown)
  end

  def test_spacing_before_curl_example_without_parameters
    assert_match(%r{POST /apps\n```\n\n#### Curl Example}, render)
  end

  def test_constant_with_a_pipe_stays_in_its_table_cells
    pointer("#/definitions/app")["properties"] = {
      "mode" => { "type" => "string", "const" => "a|b" },
    }
    row = render.lines.find { |line| line.start_with?("| **mode** |") }
    assert_equal 2, row.scan('`"a\|b"`').length
  end

  def test_render_for_constant_fields
    properties = {
      "mode" => { "type" => "string", "enum" => ["other", "fixed"], "const" => "fixed" },
      "enabled" => { "type" => "boolean", "const" => false },
      "cleared" => { "type" => "null", "const" => nil },
      "explicit" => { "type" => "number", "const" => 1, "example" => 1.0 },
      "untyped" => { "const" => "only" },
      "metadata" => { "type" => "object", "const" => { "type" => "literal" } },
    }
    pointer("#/definitions/app")["properties"] = properties

    markdown = render
    properties.each do |name, property|
      row = markdown.lines.find { |line| line.start_with?("| **#{name}** |") }
      assert_includes row, "**constant:** `#{property.fetch("const").to_json}`"
      example = property.fetch("example", property["const"]).to_json
      assert row.rstrip.end_with?(" | `#{example}` |"), row
    end
    assert_match(/\*\*mode\*\*.*\*\*one of:\*\*/, markdown)
  end

  private

  def data
    @data ||= {
      "$schema" => "http://interagent.github.io/interagent-hyper-schema",
      "description" => "My simple example API.",
      "id" => "http://example.com/schema",
      "title" => "Example API",
      "definitions" => {
        "app" => {
          "description" => "An app in our PaaS ecosystem.",
          "title" => "App",
          "type" => "object",
          "definitions" => {
            "identity" => {
              "anyOf" => [
                {
                  "$ref" => "#/definitions/app/definitions/name",
                },
              ],
            },
            "name" => {
              "description" => "The app's name.",
              "type" => "string",
            },
          },
          "links" => [
            {
              "description" => "Create a new app.",
              "href" => "/apps",
              "method" => "POST",
              "rel" => "create",
              "title" => "Create App",
            },
          ],
          "properties" => {},
        },
        "config-var" => {
          "description" => "A configuration variable for an app.",
          "title" => "Config-var",
          "type" => "object",
          "definitions" => {
            "name" => {
              "description" => "The config-var's name.",
              "type" => "string",
              "example" => "EXAMPLE",
            },
            "value" => {
              "description" => "The config-var's value.",
              "type" => "string",
              "example" => "example",
            },
            "option-type1" => {
              "type" => "string",
              "example" => "OPTION1",
              "enum" => "OPTION1",
            },
            "option-type2" => {
              "type" => "string",
              "example" => "OPTION2",
              "enum" => "OPTION2",
            },
            "patterned-string" => {
              "description" => "A string with a regex pattern applied to it.",
              "type" => "string",
              "example" => "second",
              "pattern" => "^[a-z](?:[a|b])*[a-z]*$",
            },
            "option1" => {
              "properties" => {
                "type" => {
                  "$ref" => "#/definitions/config-var/definitions/option-type1",
                },
              },
            },
            "option2" => {
              "properties" => {
                "type" => {
                  "$ref" => "#/definitions/config-var/definitions/option-type2",
                },
              },
            },
            "options" => {
              "items" => {
                "example" => "CHOICE1",
                "oneOf" => [
                  {
                    "$ref" => "#/definitions/config-var/definitions/option1",
                  },
                  {
                    "$ref" => "#/definitions/config-var/definitions/option2",
                  },
                ],
              },
            },
          },
          "links" => [
            {
              "description" => "Create many config-vars.",
              "href" => "/config-vars",
              "method" => "PATCH",
              "rel" => "instances",
              "title" => "Create Config-var",
              "schema" => {
                "type" => [
                  "array",
                ],
                "items" => {
                  "name" => {
                    "$ref" => "#/definitions/config-var/definitions/name",
                  },
                  "value" => {
                    "$ref" => "#/definitions/config-var/definitions/value",
                  },
                  "example" => [
                    { "name" => "EXAMPLE", "value" => "example" },
                  ],
                },
              },
            },
          ],
          "properties" => {
            "name" => {
              "$ref" => "#/definitions/config-var/definitions/name",
            },
            "value" => {
              "$ref" => "#/definitions/config-var/definitions/value",
            },
            "options" => {
              "$ref" => "#/definitions/config-var/definitions/options",
            },
            "patterned-string" => {
              "$ref" => "#/definitions/config-var/definitions/patterned-string",
            },
          },
        },
      },
      "links" => [
        {
          "href" => "https://example.com",
          "rel" => "self",
        },
      ],
      "properties" => {
        "app" => {
          "$ref" => "#/definitions/app",
        },
        "config-var" => {
          "$ref" => "#/definitions/config-var",
        },
      },
      "type" => "object",
    }
  end

  def pointer(path)
    JsonPointer.evaluate(data, path)
  end

  def render
    schema = Prmd::Schema.new(data)

    template = File.expand_path(File.join(File.dirname(__FILE__), "..", "..", "lib", "prmd", "templates"))

    Prmd.render(schema, template: template)
  end
end
