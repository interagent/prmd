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

  def test_anyOf_leaves_the_descriptions_of_other_attributes_alone
    app = pointer("#/definitions/app")
    app["definitions"].merge!(
      "id" => { "description" => "unique identifier of app", "type" => "string", "example" => "01" },
      "name" => { "description" => "unique name of app", "type" => "string", "example" => "example" },
    )
    id = { "$ref" => "#/definitions/app/definitions/id" }
    name = { "$ref" => "#/definitions/app/definitions/name" }
    app["properties"] = {
      "either" => { "anyOf" => [id, name] },
      "id" => id,
      "name" => name,
      "owner" => { "description" => "The owner of the app.", "anyOf" => [id, name] },
    }

    markdown = render
    assert_includes markdown, "| **either** | *string* | unique identifier or name of app |"
    assert_includes markdown, "| **id** | *string* | unique identifier of app |"
    assert_includes markdown, "| **name** | *string* | unique name of app |"
    assert_includes markdown, "| **owner** | *string* | The owner of the app. |"
  end

  def test_anyOf_shows_false_and_null_examples
    pointer("#/definitions/app")["properties"] = {
      "maintenance" => {
        "anyOf" => [
          { "type" => "boolean", "example" => false },
          { "type" => "string", "example" => "auto" },
          { "type" => "null", "example" => nil },
        ],
      },
    }

    assert_includes render, '`false` or `"auto"` or `null`'
  end

  def test_render_for_schema_with_property_defined_with_oneOf
    markdown = render

    assert_match(/\*\*options\/\[OPTION1\]\.type\*\*/, markdown)
    assert_match(/\*\*options\/\[OPTION2\]\.type\*\*/, markdown)
  end

  def test_reports_attributes_of_inline_object_alternatives_without_shared_properties
    schema = Prmd::Schema.new({
      "definitions" => {
        "a" => {
          "title" => "a",
          "type" => ["object"],
          "oneOf" => [
            { "properties" => { "c" => { "type" => "object", "description" => "c element" } }, "additionalProperties" => false },
            { "properties" => { "d" => { "type" => "object", "description" => "d element" } }, "additionalProperties" => false },
          ],
        },
      },
      "properties" => { "a" => { "$ref" => "#/definitions/a" } },
    })
    markdown = Prmd.render(schema, template: Prmd::Template.template_dirname)
    first, second = markdown.split("<summary>Alternative 2 of 2</summary>", 2)

    assert_includes first, "<summary>Alternative 1 of 2</summary>"
    assert_includes first, "| **c** | *object* | c element |"
    refute_includes first, "| **d** |"
    assert_includes second, "| **d** | *object* | d element |"
    refute_includes second, "| **c** |"
  end

  def test_resource_one_of_documents_each_object_alternative_separately
    app = pointer("#/definitions/app")
    app.delete("properties")
    app["oneOf"] = [
      { "properties" => { "value" => { "type" => "string", "example" => "text" } } },
      { "$ref" => "#/definitions/app/definitions/other" },
    ]
    app["definitions"]["other"] = {
      "properties" => { "value" => { "type" => "integer", "example" => 17 } },
    }

    first, second = render.split("<summary>Alternative 2 of 2: other</summary>", 2)
    assert_includes first, "<summary>Alternative 1 of 2</summary>"
    assert_includes first, '| **value** | *string* |  | `"text"` |'
    refute_includes first, "| **value** | *integer* |"
    assert_includes second, "| **value** | *integer* |  | `17` |"
  end

  def test_resource_one_of_keeps_shared_properties_in_their_own_table
    app = pointer("#/definitions/app")
    app["properties"] = { "shared" => { "type" => "integer" } }
    app["oneOf"] = [
      { "properties" => { "left" => { "type" => "string" } } },
      { "properties" => { "right" => { "type" => "string" } } },
    ]

    common, alternatives = render.split("<summary>Alternative 1 of 2</summary>", 2)
    assert_includes common, "| **shared** |"
    refute_includes common, "| **left** |"
    refute_includes alternatives, "| **shared** |"
    assert_includes alternatives, "| **left** |"
    assert_includes alternatives, "| **right** |"
  end

  def test_mixed_alternatives_keep_the_original_position_and_escape_the_title
    app = pointer("#/definitions/app")
    app.delete("properties")
    app["oneOf"] = [
      { "type" => "null" },
      { "title" => "Card <A> & B", "properties" => { "code" => { "type" => "integer" } } },
    ]

    markdown = render
    assert_includes markdown, "### Attributes"
    refute_includes markdown, "<summary>Alternative 1"
    assert_includes markdown, "<summary>Alternative 2 of 2: Card &lt;A&gt; &amp; B</summary>"
    assert_includes markdown, "| **code** |"
  end

  def test_resource_one_of_labels_drop_the_api_name_from_titles
    app = pointer("#/definitions/app")
    app.delete("properties")
    app["oneOf"] = [
      { "title" => "Example API - Card", "properties" => { "code" => { "type" => "integer" } } },
    ]

    assert_includes render, "<summary>Alternative 1 of 1: Card</summary>"
  end

  def test_resource_one_of_skips_boolean_alternatives
    app = pointer("#/definitions/app")
    app.delete("properties")
    app["oneOf"] = [
      true,
      { "properties" => { "code" => { "type" => "integer" } } },
    ]

    markdown = render
    refute_includes markdown, "<summary>Alternative 1"
    assert_includes markdown, "<summary>Alternative 2 of 2</summary>"
    assert_includes markdown, "| **code** |"
  end

  def test_curl_example_keeps_query_parameters_in_one_url
    link = pointer("#/definitions/app/links/0")
    link["method"] = "GET"
    link["href"] = "/apps?name={(%23%2Fdefinitions%2Fapp%2Fdefinitions%2Fname)}&page=2"
    assert_includes render, '$ curl -n "https://example.com/apps?name=${APP_NAME}&page=2"'
  end

  def test_curl_example_quotes_path_and_query_for_non_get_links
    link = pointer("#/definitions/app/links/0")
    link["method"] = "POST"
    link["href"] = "/apps/{(%23%2Fdefinitions%2Fapp%2Fdefinitions%2Fname)}?page=2"
    assert_includes render, '$ curl -n -X POST "https://example.com/apps/${APP_NAME}?page=2"'
  end

  def test_curl_example_expands_hyphenated_definitions_in_query
    definitions = pointer("#/definitions/app/definitions")
    definitions["created-at"] = definitions["name"].dup
    link = pointer("#/definitions/app/links/0")
    link["method"] = "GET"
    link["href"] = "/apps?since={(%23%2Fdefinitions%2Fapp%2Fdefinitions%2Fcreated-at)}"
    assert_includes render, '$ curl -n "https://example.com/apps?since=${APP_CREATED_AT}"'
  end

  def test_curl_example_escapes_shell_characters_in_query
    link = pointer("#/definitions/app/links/0")
    link["method"] = "GET"
    link["href"] = "/apps?name=$HOME!"
    assert_includes render, %q($ curl -n "https://example.com/apps?name=\$HOME%21")
  end

  def test_curl_example_escapes_single_quotes_in_the_request_body
    link = pointer("#/definitions/app/links/0")
    link["schema"] = {
      "type" => "object",
      "properties" => { "note" => { "description" => "A note.", "type" => "string", "example" => "it's" } },
    }
    # The shell has no escape inside single quotes, so end and reopen them
    assert_includes render, %q(  "note": "it'\''s")
  end

  def test_curl_example_continues_get_parameters_without_headers
    use_get_link_with_parameters
    assert_includes render, "$ curl -n https://example.com/apps \\\n -G \\\n  -d name=example\n```"
  end

  def test_curl_example_continues_get_parameters_with_headers
    use_get_link_with_parameters["http_header"] = { "X-Custom" => "a" }
    assert_includes render,
      "$ curl -n https://example.com/apps \\\n -G \\\n  -d name=example \\\n  -H \"X-Custom: a\"\n```"
  end

  def test_curl_example_keeps_false_query_parameters
    use_get_link_with_parameters
    pointer("#/definitions/app/links/0/schema/properties")["archived"] = { "type" => "boolean", "example" => false }
    assert_includes render, "-d archived=false"
  end

  def test_curl_example_without_parameters_or_headers_is_one_line
    link = pointer("#/definitions/app/links/0")
    link["method"] = "GET"
    link.delete("schema")
    assert_includes render, "$ curl -n https://example.com/apps\n```"
  end

  def test_attribute_links_follow_the_sorted_names
    pointer("#/definitions/app")["properties"] = {
      "config" => {
        "properties" => { "name" => { "$ref" => "#/definitions/config-var/definitions/name" } },
      },
      "config-id" => { "type" => "string" },
    }

    markdown = render
    assert_includes markdown, "| **config-id** |"
    assert_includes markdown, "| **[config:name](#resource-config-var)** |"
    assert_includes markdown, '<a name="resource-config-var"></a>'
  end

  def test_array_variants_do_not_shift_the_next_attribute_link
    pointer("#/definitions/app")["properties"] = {
      "options" => { "$ref" => "#/definitions/config-var/definitions/options" },
      "value" => { "$ref" => "#/definitions/config-var/definitions/value" },
    }

    markdown = render
    assert_includes markdown, "| **[options/[OPTION1].type](#resource-config-var)** |"
    assert_includes markdown, "| **[options/[OPTION2].type](#resource-config-var)** |"
    assert_includes markdown, "| **[value](#resource-config-var)** |"
  end

  def test_nullable_object_links_to_the_resource_shared_by_its_properties
    pointer("#/definitions/app")["properties"] = {
      "config" => {
        "type" => ["object", "null"],
        "properties" => {
          "name" => { "$ref" => "#/definitions/config-var/definitions/name" },
          "value" => { "$ref" => "#/definitions/config-var/definitions/value" },
        },
      },
    }

    assert_includes render, "| **[config](#resource-config-var)** |"
  end

  def test_nullable_object_with_a_local_child_does_not_inherit_a_link
    pointer("#/definitions/app")["properties"] = {
      "config" => {
        "type" => ["object", "null"],
        "properties" => {
          "name" => { "$ref" => "#/definitions/config-var/definitions/name" },
          "local" => { "$ref" => "#/definitions/app/definitions/name" },
        },
      },
    }

    markdown = render
    assert_includes markdown, "| **config** |"
    assert_includes markdown, "| **config:local** |"
    assert_includes markdown, "| **[config:name](#resource-config-var)** |"
  end

  def test_inline_array_variants_are_named_by_their_index
    pointer("#/definitions/app")["properties"] = {
      "options" => {
        "type" => ["array"],
        "items" => {
          "oneOf" => [
            { "properties" => { "size" => { "type" => "integer" } } },
            { "properties" => { "color" => { "type" => "string" } } },
          ],
        },
      },
    }

    markdown = render
    assert_includes markdown, "| **options/[0].size** |"
    assert_includes markdown, "| **options/[1].color** |"
  end

  def test_nullable_array_of_scalars_renders_one_row
    pointer("#/definitions/app")["properties"] = {
      "tags" => { "type" => ["array", "null"], "items" => { "type" => "string" } },
    }

    assert_equal 1, render.lines.count { |line| line.start_with?("| **tags** |") }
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

  def test_render_for_recursive_schemas
    app = pointer("#/definitions/app")
    app["definitions"]["name"]["example"] = "example"
    app["properties"] = {
      "name" => { "$ref" => "#/definitions/app/definitions/name" },
      "parent" => { "$ref" => "#/definitions/app" },
      "forks" => {
        "description" => "Copies of this app.",
        "type" => "array",
        "items" => { "$ref" => "#/definitions/app" },
      },
    }

    markdown = render
    assert_includes markdown, "| **parent** | *object* | An app in our PaaS ecosystem. |  |"
    # One level is shown, then the references inside it are left empty
    assert_includes markdown, '| `[{"name":"example","parent":{},"forks":[]}]` |'
    example = JSON.parse(markdown[/```json\n(.*?)```/m, 1])
    assert_equal({ "name" => "example", "parent" => {}, "forks" => [] }, example)
  end

  def test_recursive_arrays_and_nullable_references_have_one_row
    app = pointer("#/definitions/app")
    replies = { "$ref" => "#/definitions/app/definitions/replies" }
    tree = { "$ref" => "#/definitions/app/definitions/tree" }
    app["definitions"]["replies"] = {
      "type" => "array",
      "items" => { "type" => "object", "properties" => { "replies" => replies } },
    }
    app["definitions"]["tree"] = { "type" => "array", "items" => tree }
    app["properties"] = {
      "parent" => { "$ref" => "#/definitions/app", "type" => ["object", "null"] },
      "replies" => replies,
      "variants" => { "type" => "array", "items" => { "oneOf" => [{ "$ref" => "#/definitions/app" }] } },
      "tree" => tree,
    }
    markdown = render
    %w[parent replies/replies variants tree].each do |key|
      assert_equal 1, markdown.scan("**#{key}**").size, key
    end
    example = JSON.parse(markdown[/```json\n(.*?)```/m, 1])
    assert_equal [[]], example["tree"]
  end

  def test_mutual_references_stop_at_the_original_resource
    app = pointer("#/definitions/app")
    app["definitions"]["account"] = {
      "type" => "object", "properties" => { "app" => { "$ref" => "#/definitions/app" } },
    }
    app["properties"] = { "account" => { "$ref" => "#/definitions/app/definitions/account" } }
    assert_equal 1, render.scan("**account:app**").size
  end

  def test_a_schema_used_twice_is_not_recursive
    app = pointer("#/definitions/app")
    app["definitions"]["owner"] = {
      "type" => "object",
      "properties" => { "email" => { "description" => "An address.", "type" => "string", "example" => "a@example.com" } },
    }
    app["properties"] = %w[creator owner].to_h { |name| [name, { "$ref" => "#/definitions/app/definitions/owner" }] }

    markdown = render
    assert_includes markdown, "**creator:email**"
    assert_includes markdown, "**owner:email**"
    example = JSON.parse(markdown[/```json\n(.*?)```/m, 1])
    assert_equal({ "email" => "a@example.com" }, example["owner"])
  end

  def test_values_with_a_pipe_stay_in_their_table_cells
    pointer("#/definitions/app")["properties"] = {
      "separator" => {
        "description" => "How to join.",
        "type" => "string",
        "enum" => ["a|b", "a,b"],
        "default" => "a|b",
        "example" => "a|b",
      },
    }

    row = render.lines.grep(/\*\*separator\*\*/).first
    assert_equal 4, row.scan(/(?<!\\)\|/).size - 1
    assert_includes row, '**default:** `"a\|b"`'
    assert_includes row, '**one of:**`"a\|b"` or `"a,b"`'
    assert_includes row, '| `"a\|b"` |'
  end

  def test_render_for_false_and_null_as_default
    pointer("#/definitions/app")["properties"] = {
      "archived" => { "description" => "Hidden from lists.", "type" => "boolean", "default" => false },
      "parent" => { "description" => "Parent app.", "type" => ["null", "string"], "default" => nil },
    }
    markdown = render
    assert_includes markdown, "| **archived** | *boolean* | Hidden from lists.<br/> **default:** `false` |"
    assert_includes markdown, "| **parent** | *nullable string* | Parent app.<br/> **default:** `null` |"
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

  def test_render_for_regex_patterns_with_literal_html_characters
    pointer("#/definitions/app")["properties"] = {
      "kind" => { "type" => "string", "pattern" => "List<User> &lt; \"quoted\" 'plain' [a|b]*" },
    }

    assert_includes render, "<pre>List&lt;User&gt; &amp;lt; \"quoted\" 'plain' &lbrack;a&vert;b]&ast;</pre>"
  end

  def test_render_for_regex_patterns_with_backslashes
    pointer("#/definitions/app")["properties"] = {
      "kind" => { "type" => "string", "pattern" => '\<b\> a\&b \[x\]\*\| \w+\.com' },
    }

    expected = "<pre>&bsol;&lt;b&bsol;&gt; a&bsol;&amp;b " \
      "&bsol;&lbrack;x&bsol;]&bsol;&ast;&bsol;&vert; &bsol;w+&bsol;.com</pre>"
    assert_includes render, expected
  end

  def test_render_for_regex_patterns_with_underscores_and_backticks
    pointer("#/definitions/app")["properties"] = {
      "kind" => { "type" => "string", "pattern" => "__foo__ `bar` [_|`]* &lowbar; &grave;" },
    }

    expected = "<pre>&lowbar;&lowbar;foo&lowbar;&lowbar; &grave;bar&grave; " \
      "&lbrack;&lowbar;&vert;&grave;]&ast; &amp;lowbar; &amp;grave;</pre>"
    assert_includes render, expected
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

  def use_get_link_with_parameters
    pointer("#/definitions/app/links/0").merge!(
      "method" => "GET",
      "schema" => { "properties" => { "name" => { "$ref" => "#/definitions/app/definitions/name" } } },
    )
  end

  def render
    schema = Prmd::Schema.new(data)

    template = File.expand_path(File.join(File.dirname(__FILE__), "..", "..", "lib", "prmd", "templates"))

    Prmd.render(schema, template: template)
  end
end
