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

  def test_render_json_request_with_description_only_property
    pointer("#/definitions/app/links/0")["schema"] = {
      "type" => "object",
      "properties" => { "n" => { "description" => "Description only." } },
    }

    curl = render.split("#### Curl Example", 2).last.split("```", 3)[1]
    assert_includes curl, '-H "Content-Type: application/json"'
    assert_match(/-d '\{\s*"n": null\s*\}'/, curl)
  end

  def test_render_form_encoded_request
    link = pointer("#/definitions/app/links/0")
    link["encType"] = "application/x-www-form-urlencoded"
    link["schema"] = {
      "type" => "object",
      "example" => {
        "product name" => "Ruby & tea + cake", "available" => false,
        "tag" => ["a/b", "c"], "size" => { "unit" => "cm" },
      },
    }
    markdown = render
    assert_includes markdown, "-d 'product+name=Ruby+%26+tea+%2B+cake&available=false&tag%5B%5D=a%2Fb&tag%5B%5D=c&size%5Bunit%5D=cm'"
    assert_includes markdown, '-H "Content-Type: application/x-www-form-urlencoded"'

    link.delete("encType")
    markdown = render
    assert_includes markdown, '"product name": "Ruby & tea + cake"'
    assert_includes markdown, '-H "Content-Type: application/json"'
  end

  def test_render_form_with_link_level_properties
    link = pointer("#/definitions/app/links/0")
    link["encType"] = 'Application/X-Www-Form-Urlencoded; charset="UTF-8"'
    link["properties"] = {
      "name" => { "description" => "name of the product" },
      "size" => { "type" => "object", "properties" => { "unit" => { "description" => "units" } } },
      "tags" => { "type" => "array", "items" => { "description" => "tag" } },
    }

    body = "-d 'name=&size%5Bunit%5D=&tags%5B%5D='"
    assert_includes render, body
    assert_includes render, '-H "Content-Type: application/x-www-form-urlencoded"'

    link["schema"] = { "type" => "object", "properties" => {} }
    assert_includes render, "-d ''"
    refute_includes render, body
    link.delete("schema")
    link["method"] = "GET"
    refute_includes render, body

    link["method"] = "POST"
    link["properties"] = { "extension" => true }
    refute_includes render, "extension="
  end

  def test_form_request_respects_explicit_content_type_header
    link = pointer("#/definitions/app/links/0")
    link["encType"] = "application/x-www-form-urlencoded"
    link["schema"] = { "properties" => { "name" => { "type" => "string" } } }
    link["http_header"] = { "content-type" => "application/vnd.example+json" }

    curl = render.split("#### Curl Example", 2).last.split("```", 3)[1]
    assert_includes curl, '"name": "example"'
    assert_includes curl, '-H "content-type: application/vnd.example+json"'
    refute_match(/-H "Content-Type:/, curl)
  end

  def test_render_for_regex_patterns_with_pipes
    expression = /<pre>\^&lbrack;a-z\]\(\?:&lbrack;a&vert;b\]\)&ast;&lbrack;a-z]&ast;\$/
    markdown = render
    assert_match expression, markdown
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
