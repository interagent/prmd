require_relative "helpers"

module Prmd
  class LinkTest < Minitest::Test
    include PrmdLinkTestHelpers

    def test_shared_parameter_definition_is_expanded_once_per_path
      ref = { "$ref" => "#/definitions/person" }
      schema = Prmd::Schema.new({
        "definitions" => {
          "person" => {
            "type" => "object",
            "properties" => { "name" => { "type" => "string" }, "parent" => ref },
            "required" => ["name"],
          },
        },
      })
      link = Link.new("schema" => { "properties" => { "from" => ref, "to" => ref } })

      required, optional = link.required_and_optional_parameters(schema)
      assert_equal %w[from:name to:name], required.keys
      assert_equal %w[from:parent to:parent], optional.keys
    end

    [
      {
        title: "no_required",
        required: {},
        optional: { "user:email" => "string", "user:name" => "string" },
      },
      {
        title: "parent_required",
        optional: {},
        required: { "user:email" => "string", "user:name" => "string" },
      },
      {
        title: "child_required",
        optional: { "user:name" => "string" },
        required: { "user:email" => "string" },
      },
      {
        title: "multiple_nested_required",
        optional: { "user:name" => "string" },
        required: { "user:email" => "string",
                    "address:street" => "string",
                    "address:zip" => "string", },
      },
    ].each do |test_hash|
      define_method "test_#{test_hash[:title]}" do
        subject = Prmd::Link.new(send("link_#{test_hash[:title]}"))
        required, optional = subject.required_and_optional_parameters

        assert_equal required, test_hash[:required]
        assert_equal optional, test_hash[:optional]
      end
    end
  end
end
