# frozen_string_literal: true

module MyApplicationName
  class AppConfigLoader
    def self.load_libraries
      require "csv"
      require "time"
      require "json"
      require "yaml"
      require "net/http"
      require "uri"
      require "openssl"
      require "fileutils"
      require "nokogiri"

      require_relative "dsl"
      require_relative "configurator"
      require_relative "auto_ria_parser"
      require_relative "engine"
    end

    def initialize(config_path)
      @config_path = config_path
    end

    def load
      raise Errno::ENOENT, "Файл конфігурації не знайдено: #{@config_path}" unless File.exist?(@config_path)

      raw_yaml = File.read(@config_path, encoding: "UTF-8")
      data = YAML.safe_load(raw_yaml, permitted_classes: [Symbol], aliases: true)
      raise ArgumentError, "Некоректний формат YAML у #{@config_path}" unless data.is_a?(Hash)

      data
    end
  end
end