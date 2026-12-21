require_relative "helpers"

class SchemaTest < Minitest::Test
  def test_property_named_const_is_still_a_schema
    schema = Prmd::Schema.new({
      "properties" => {
        "const" => { "type" => "object", "const" => { "type" => "literal" } },
      },
    })
    property = schema["properties"]["const"]
    assert_equal ["object"], property["type"]
    assert_equal({ "type" => "literal" }, property["const"])
  end

  def test_dereference_with_ref
    key, value = user_input_schema.dereference(
      "$ref" => "#/definitions/user/definitions/id",
    )
    assert_equal(key,   "#/definitions/user/definitions/id")
    user_id = user_input_schema["definitions"]["user"]["definitions"]["id"]
    assert_equal(value, user_id)
  end

  def test_dereference_without_ref
    key, value = user_input_schema.dereference(
      "#/definitions/user/definitions/id",
    )
    assert_equal(key,   "#/definitions/user/definitions/id")
    user_id = user_input_schema["definitions"]["user"]["definitions"]["id"]
    assert_equal(value, user_id)
  end

  def test_dereference_with_nested_ref
    key, value = user_input_schema.dereference(
      "$ref" => "#/definitions/user/definitions/identity",
    )
    assert_equal(key,   "#/definitions/user/definitions/id")
    user_id = user_input_schema["definitions"]["user"]["definitions"]["id"]
    assert_equal(value, user_id)
  end

  def test_dereference_with_local_context
    key, value = user_input_schema.dereference(
      "$ref" => "#/definitions/user/properties/id",
      "override" => true,
    )
    assert_equal(key,   "#/definitions/user/definitions/id")
    user_id = user_input_schema["definitions"]["user"]["definitions"]["id"]
    assert_equal(value, { "override" => true }.merge(user_id))
  end
end
