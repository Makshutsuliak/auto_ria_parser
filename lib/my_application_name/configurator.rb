# frozen_string_literal: true

module MyApplicationName
  class Configurator
    attr_reader :raw_config

    def initialize(raw_config)
      @raw_config = raw_config
    end

    def configure
      app_cfg = @raw_config.fetch("app", {}) || {}
      parser_cfg = @raw_config.fetch("parser", {}) || {}
      output_cfg = @raw_config.fetch("output", {}) || {}

      regions = parser_cfg.fetch("regions", {})
      raise ArgumentError, "У конфігурації не задано перелік областей (parser.regions)" unless regions.is_a?(Hash) && !regions.empty?

      root_dir = defined?(APP_ROOT) ? APP_ROOT : Dir.pwd
      raw_all_path = output_cfg["path"].to_s.strip
      raw_fresh_path = output_cfg["fresh_path"].to_s.strip
      raw_csv_all = output_cfg["csv_path"].to_s.strip
      raw_csv_fresh = output_cfg["csv_fresh_path"].to_s.strip

      all_json = File.expand_path(raw_all_path.empty? ? "storage/cars_all.json" : raw_all_path, root_dir)
      fresh_json = File.expand_path(raw_fresh_path.empty? ? "storage/cars_fresh.json" : raw_fresh_path, root_dir)
      all_csv = File.expand_path(raw_csv_all.empty? ? all_json.sub(/\.json\z/i, ".csv") : raw_csv_all, root_dir)
      fresh_csv = File.expand_path(raw_csv_fresh.empty? ? fresh_json.sub(/\.json\z/i, ".csv") : raw_csv_fresh, root_dir)

      dsl = ScraperDsl.new
      dsl.title(app_cfg.fetch("name", "AutoRia New Cars Scraper"))
      dsl.timeout(app_cfg.fetch("timeout", 15))
      dsl.search_url(parser_cfg.fetch("base_url", ScraperDsl::DEFAULT_BASE_URL))
      dsl.max_price_usd(parser_cfg.fetch("max_price_usd", 1000))
      dsl.pages(
        start_at: parser_cfg.fetch("start_page", 0),
        limit: parser_cfg.fetch("max_pages", 10),
        delay: parser_cfg.fetch("delay_seconds", 1.5)
      )
      dsl.exchange_rate(uah_per_usd: parser_cfg.fetch("uah_per_usd", 41.5))
      dsl.debug_mode(parser_cfg.fetch("debug", false))

      regions.each do |region_name, places|
        dsl.region(region_name, places)
      end

      dsl.save_json(all: all_json, fresh: fresh_json)
      dsl.save_csv(all: all_csv, fresh: fresh_csv)

      dsl.to_settings
    end
  end
end