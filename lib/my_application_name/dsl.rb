# frozen_string_literal: true

module MyApplicationName
  class ScraperDsl
    DEFAULT_BASE_URL =
      "https://auto.ria.com/uk/search/?search_type=2&category=1&all[0].any[0].state=25&all[0].any[1].state=3&all[0].any[2].state=15&price[0]=1&price[2]=1000&abroad=0&customs_cleared=1&limit=100"

    attr_reader :definition

    def self.define(&block)
      dsl = new
      dsl.instance_eval(&block) if block_given?
      dsl.to_settings
    end

    def initialize(base_settings = {})
      root_dir = defined?(APP_ROOT) ? APP_ROOT : Dir.pwd
      @definition = {
        name: base_settings.fetch(:name, "AutoRia New Cars Scraper"),
        timeout: base_settings.fetch(:timeout, 15),
        base_url: base_settings.fetch(:base_url, DEFAULT_BASE_URL),
        max_price_usd: base_settings.fetch(:max_price_usd, 1000.0),
        max_pages: base_settings.fetch(:max_pages, 10),
        start_page: base_settings.fetch(:start_page, 0),
        delay_seconds: base_settings.fetch(:delay_seconds, 1.5),
        uah_per_usd: base_settings.fetch(:uah_per_usd, 41.5),
        debug: base_settings.fetch(:debug, false),
        regions: (base_settings.fetch(:regions, {}) || {}).transform_keys(&:to_s),
        output_path: base_settings.fetch(:output_path, File.expand_path("storage/cars_all.json", root_dir)),
        fresh_output_path: base_settings.fetch(:fresh_output_path, File.expand_path("storage/cars_fresh.json", root_dir)),
        csv_all_path: base_settings.fetch(:csv_all_path, File.expand_path("storage/cars_all.csv", root_dir)),
        csv_fresh_path: base_settings.fetch(:csv_fresh_path, File.expand_path("storage/cars_fresh.csv", root_dir))
      }
    end

    def title(value)
      @definition[:name] = value.to_s
    end

    def search_url(url)
      @definition[:base_url] = url.to_s
    end

    def max_price_usd(amount)
      @definition[:max_price_usd] = Float(amount)
    end

    def pages(start_at: 0, limit: 10, delay: 1.5)
      @definition[:start_page] = Integer(start_at)
      @definition[:max_pages] = Integer(limit)
      @definition[:delay_seconds] = Float(delay)
    end

    def exchange_rate(uah_per_usd:)
      @definition[:uah_per_usd] = Float(uah_per_usd)
    end

    def timeout(seconds)
      @definition[:timeout] = Integer(seconds)
    end

    def debug_mode(enabled = true)
      @definition[:debug] = [true, "true", 1, "1"].include?(enabled)
    end

    def region(name, *places)
      region_key = name.to_s
      @definition[:regions][region_key] = places.flatten.map(&:to_s)
    end

    def save_json(all:, fresh:)
      root_dir = defined?(APP_ROOT) ? APP_ROOT : Dir.pwd
      @definition[:output_path] = File.expand_path(all.to_s, root_dir)
      @definition[:fresh_output_path] = File.expand_path(fresh.to_s, root_dir)
    end

    def save_csv(all:, fresh:)
      root_dir = defined?(APP_ROOT) ? APP_ROOT : Dir.pwd
      @definition[:csv_all_path] = File.expand_path(all.to_s, root_dir)
      @definition[:csv_fresh_path] = File.expand_path(fresh.to_s, root_dir)
    end

    def to_settings
      @definition.dup
    end
  end
end