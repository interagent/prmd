require "ostruct"
require "uri"

module Prmd
  class Link
    FORM_CONTENT_TYPE = "application/x-www-form-urlencoded".freeze

    def initialize(link_schema)
      @link_schema = link_schema
    end

    def required_and_optional_parameters(schema = nil)
      @schema = schema
      @params = { required: {}, optional: {} }
      recurse_properties(Schema.new(resolve(@link_schema["schema"])))
      [@params[:required], @params[:optional]]
    end

    def form_encoded?
      form_media_type?(@link_schema["encType"])
    end

    # Forms have named fields. Use the same bracket notation as the default
    # query examples for nested object and array fields.
    def form_body(schema, data, content_type)
      return if content_type && !form_media_type?(content_type)

      # Older link descriptions put field definitions on the link itself.
      if !@link_schema.key?("schema") && @link_schema["properties"].is_a?(Hash)
        fields = @link_schema["properties"]
        return unless fields.values.all?(Hash)
        data = fields.transform_values do |field|
          _, definition = schema.dereference(field)
          schema.schema_value_example(definition)
        end
      end
      URI.encode_www_form(form_fields(data)) if data.is_a?(Hash)
    end

    private

    def form_media_type?(value)
      value.to_s.split(";", 2).first.to_s.strip.casecmp?(FORM_CONTENT_TYPE)
    end

    def form_fields(value, name = nil)
      case value
      when Hash
        value.flat_map { |k, v| form_fields(v, name ? "#{name}[#{k}]" : k) }
      when Array
        value.flat_map { |v| form_fields(v, "#{name}[]") }
      else
        [[name, value.to_s]]
      end
    end

    def resolve(property)
      return property unless @schema && property.is_a?(Hash) && property.key?("$ref")

      @schema.dereference(property).last
    end

    def recurse_properties(schema, prefix = "", parent_required = false, parents = [])
      return unless schema.has_properties?

      parents += [schema.properties]
      schema.properties.keys.each do |prop_name|
        prop = schema.properties[prop_name]
        pref = "#{prefix}#{prop_name}"
        required = parent_required || schema.property_is_required?(prop_name)

        handle_property(prop, pref, required, parents)
      end
    end

    def handle_property(property, prefix, required, parents)
      property = resolve(property)
      children = Schema.new(property) if property_is_object?(property["type"])
      return categorize_parameter(prefix, property, required) unless children&.has_properties?

      # The table also expands properties. Only the classifier should visit children.
      row = property.reject { |key, _| key == "properties" }
      if parents.any? { |props| props.equal?(children.properties) }
        return categorize_parameter(prefix, row, required)
      end

      categorize_parameter(prefix, row, required) if property["type"].include?("null")
      recurse_properties(children, "#{prefix}:", required, parents)
    end

    def property_is_object?(type)
      return false unless type
      type == "object" || type.include?("object")
    end

    def categorize_parameter(name, param, required = false)
      @params[(required ? :required : :optional)][name] = param
    end

    class Schema < OpenStruct
      def has_properties?
        properties && !properties.empty?
      end

      def property_is_required?(property_name)
        return false unless required
        required.include?(property_name)
      end
    end
  end
end
