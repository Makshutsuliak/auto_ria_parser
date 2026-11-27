# frozen_string_literal: true

APP_ROOT = File.expand_path(__dir__)
$LOAD_PATH.unshift(File.join(APP_ROOT, "lib")) unless $LOAD_PATH.include?(File.join(APP_ROOT, "lib"))

require_relative "lib/my_application_name/app_config_loader"

module MyApplicationName
  module Main
    def self.call
      AppConfigLoader.load_libraries
      raw_config = AppConfigLoader.new(File.join(APP_ROOT, "config/app.yml")).load
      settings = Configurator.new(raw_config).configure
      Engine.run(settings)
    end
  end
end

begin
  MyApplicationName::Main.call
rescue LoadError => e
  warn "[Load Error] Помилка завантаження бібліотеки: #{e.message}"
  warn e.backtrace.first(5).join("\n")
  exit(1)
rescue StandardError => e
  warn "[#{e.class}] #{e.message}"
  warn e.backtrace.first(5).join("\n")
  exit(1)
end