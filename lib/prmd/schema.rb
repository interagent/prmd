require "json"
require "yaml"

# :nodoc:
module Prmd
  # @api private
  DefaultExamples = {
    "boolean" => true,
    "integer" => 42,
    "number" => 42.0,
    "string" => "example",

    "date" => "2015-01-01",
    "date-time" => "2015-01-01T12:00:00Z",
    "email" => "username@example.com",
    "hostname" => "example.com",
    "ipv4" => "192.0.2.1",
    "ipv6" => "2001:DB8::1",
    "uuid" => "01234567-89ab-cdef-0123-456789abcdef",
  }

  # Schema object
  class Schema
    # @return [Hash] data
    attr_reader :data

    # @param [Hash<String, Object>] new_data
    def initialize(new_data = {}, options = {})
      @data = convert_type_to_array(new_data, options)
      @schemata_examples = {}
      # Properties whose example is being built, to stop at recursive references
      @example_path = {}.compare_by_identity
    end

    #
    # @param [Object] datum
    # @param [Boolean] schema_map whether keys are names of schemas
    # @return [Object] same type as the input object
    def convert_type_to_array(datum, options, schema_map = false)
      case datum
      when Array
        datum.map { |element| convert_type_to_array(element, options) }
      when Hash
        if datum.key?("type") && datum["type"].is_a?(String) && !options[:type_as_string]
          datum["type"] = [*datum["type"]]
        end
        datum.each_with_object({}) do |(k, v), hash|
          # In a schema map, "const" can be a property name rather than a literal.
          hash[k] = if schema_map || (k != "example" && k != "const")
            named = !schema_map && %w[properties patternProperties definitions $defs].include?(k)
            convert_type_to_array(v, options, named)
          else
            v
          end
        end
      else
        datum
      end
    end

    # @param [String] key
    # @return [Object]
    def [](key)
      @data[key]
    end

    # @param [String] key
    # @param [Object] value
    def []=(key, value)
      @data[key] = value
    end

    # Merge schema data with provided schema
    #
    # @param [Hash, Prmd::Schema] schema
    # @return [void]
    def merge!(schema)
      if schema.is_a?(Schema)
        @data.merge!(schema.data)
      else
        @data.merge!(schema)
      end
    end

    #
    # @param [Hash, String] reference
    def dereference(reference)
      if reference.is_a?(Hash)
        if reference.key?("$ref")
          value = reference.dup
          key = value.delete("$ref")
        else
          return [nil, reference] # no dereference needed
        end
      else
        key, value = reference, {}
      end
      begin
        datum = @data
        key.gsub(/[^#]*#\//, "").split("/").each do |fragment|
          datum = datum[fragment]
        end
        # last dereference will have nil key, so compact it out
        # [-2..-1] should be the final key reached before deref
        dereferenced_key, dereferenced_value = dereference(datum)
        [
          [key, dereferenced_key].compact.last,
          [dereferenced_value, value].inject({}, &:merge),
        ]
      rescue => error
        warn("Failed to dereference `#{key}`")
        raise error
      end
    end

    # @param [Hash] value
    def schema_value_example(value)
      if value.key?("example")
        value["example"]
      elsif value.key?("const")
        value["const"]
      elsif value.key?("anyOf")
        id_ref = value["anyOf"].find do |ref|
          ref["$ref"] && ref["$ref"].split("/").last == "id"
        end
        ref = id_ref || value["anyOf"].first
        schema_example(ref)
      elsif value.key?("allOf")
        value["allOf"].map { |ref| schema_example(ref) }.reduce({}, &:merge)
      elsif value.key?("properties") # nested properties
        schema_example(value)
      elsif value.key?("items") # array of objects
        _, items = dereference(value["items"])
        if value["items"].key?("example")
          if items["example"].is_a?(Array)
            items["example"]
          else
            [items["example"]]
          end
        elsif @example_path.key?(items["properties"]) || @example_path.key?(value["items"])
          [] # the items are what this example is part of
        else
          begin
            @example_path[value["items"]] = true
            [schema_example(items)]
          ensure
            @example_path.delete(value["items"])
          end
        end
      elsif value.key?("enum")
        value["enum"][0]
      elsif DefaultExamples.key?(value["format"])
        DefaultExamples[value["format"]]
      elsif value["type"]
        DefaultExamples[value["type"][0]]
      end
    end

    # @param [Hash, String] schema
    def schema_example(schema)
      _, dff_schema = dereference(schema)

      if dff_schema.key?("example") || dff_schema.key?("const")
        schema_value_example(dff_schema)
      elsif dff_schema.key?("properties")
        properties = dff_schema["properties"]
        return {} if @example_path.key?(properties)

        begin
          @example_path[properties] = true
          example = {}
          properties.each do |key, value|
            _, value = dereference(value)
            example[key] = schema_value_example(value)
          end
          example
        ensure
          @example_path.delete(properties)
        end
      elsif dff_schema.key?("items")
        schema_value_example(dff_schema)
      end
    end

    # @param [String] schemata_id
    def schemata_example(schemata_id)
      _, schema = dereference("#/definitions/#{schemata_id}")
      @schemata_examples[schemata_id] ||= schema_example(schema)
    end

    # Retrieve this schema's href
    #
    # @return [String, nil]
    def href
      (@data["links"] && @data["links"].find { |link| link["rel"] == "self" } || {})["href"]
    end

    # Convert Schema to JSON
    #
    # @return [String]
    def to_json
      new_json = JSON.pretty_generate(@data)
      # nuke empty lines
      new_json.split("\n").reject(&:empty?).join("\n") + "\n"
    end

    # Convert Schema to YAML
    #
    # @return [String]
    def to_yaml
      YAML.dump(@data)
    end

    # Convert Schema to String
    #
    # @return [String]
    def to_s
      to_json
    end

    private :convert_type_to_array
    protected :data
  end
end
