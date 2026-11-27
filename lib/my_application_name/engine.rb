# frozen_string_literal: true

module MyApplicationName
  class Engine
    CSV_HEADERS = %w[
      title
      price_usd
      region
      locality
      mileage
      engine
      gearbox
      published_at
      favorites_count
      url
    ].freeze

    def self.run(settings)
      new(settings).run
    end

    def initialize(settings)
      @settings = settings
    end

    def run
      puts "Запуск #{@settings[:name]} (ліміт ціни: $#{@settings[:max_price_usd].to_i})..."
      puts "Області: #{@settings[:regions].keys.join(', ')}"

      parser = AutoRiaParser.new(@settings)
      listings = parser.fetch_listings

      truly_new, total_count = sync_files(listings)
      print_summary(listings, truly_new)

      puts "Готово. Свіжих авто додано: #{truly_new.size}. Усього в базі: #{total_count}"
      puts "  JSON загальний: #{@settings[:output_path]}"
      puts "  JSON новинок:   #{@settings[:fresh_output_path]}"
      puts "  CSV загальний:  #{@settings[:csv_all_path]}"
      puts "  CSV новинок:    #{@settings[:csv_fresh_path]}"
    end

    private

    def print_summary(listings, truly_new)
      puts "\nЗнайдено за фільтрами за прохід: #{listings.size} | Нових (раніше не було): #{truly_new.size}"
      truly_new.each_with_index do |car, index|
        loc_str = car[:locality] || "не вказано"
        mil_str = car[:mileage] || "не вказано"
        eng_str = car[:engine] || "не вказано"
        gbx_str = car[:gearbox] || "не вказано"
        date_str = car[:published_at] || "не вказано"
        fav_str = car[:favorites_count].nil? ? "не вказано" : car[:favorites_count].to_s

        puts "  [НОВЕ #{index + 1}] [#{car[:region]} / #{loc_str}] #{car[:title]} — $#{car[:price_usd]}"
        puts "        Пробіг: #{mil_str} | Мотор: #{eng_str} | КПП: #{gbx_str}"
        puts "        Дата: #{date_str} | Обраних: #{fav_str} | URL: #{car[:url]}"
      end
      puts ""
    end

    def sync_files(listings)
      root_dir = defined?(APP_ROOT) ? APP_ROOT : Dir.pwd
      all_json_path = ensure_path(@settings[:output_path], File.expand_path("storage/cars_all.json", root_dir))
      fresh_json_path = ensure_path(@settings[:fresh_output_path], File.expand_path("storage/cars_fresh.json", root_dir))
      all_csv_path = ensure_path(@settings[:csv_all_path], all_json_path.sub(/\.json\z/i, ".csv"))
      fresh_csv_path = ensure_path(@settings[:csv_fresh_path], fresh_json_path.sub(/\.json\z/i, ".csv"))

      [all_json_path, fresh_json_path, all_csv_path, fresh_csv_path].each do |p|
        FileUtils.mkdir_p(File.dirname(p))
      end

      existing_records = load_existing_records(all_json_path)
      known_urls = {}
      existing_records.each do |rec|
        url = (rec["url"] || rec[:url]).to_s.strip
        known_urls[url] = true unless url.empty?
      end

      truly_new = []
      listings.each do |item|
        url = item[:url].to_s.strip
        next if url.empty? || known_urls[url]

        known_urls[url] = true
        truly_new << item
      end

      updated_all = existing_records + truly_new

      File.write(all_json_path, JSON.pretty_generate(updated_all), encoding: "UTF-8")
      File.write(fresh_json_path, JSON.pretty_generate(truly_new), encoding: "UTF-8")

      write_csv(all_csv_path, updated_all)
      write_csv(fresh_csv_path, truly_new)

      [truly_new, updated_all.size]
    end

    def ensure_path(candidate, fallback)
      str = candidate.to_s.strip
      str.empty? ? fallback : str
    end

    def load_existing_records(path)
      return [] unless File.exist?(path)

      raw = File.read(path, encoding: "UTF-8").strip
      return [] if raw.empty?

      parsed = JSON.parse(raw)
      parsed.is_a?(Array) ? parsed : []
    rescue JSON::ParserError
      []
    end

    def write_csv(path, records)
      File.open(path, "w:UTF-8") do |file|
        file.write("\uFEFF")
        csv_text = CSV.generate(headers: CSV_HEADERS, write_headers: true) do |csv|
          records.each do |rec|
            row = CSV_HEADERS.map do |col|
              val = rec.key?(col) ? rec[col] : rec[col.to_sym]
              val.nil? ? "" : val
            end
            csv << row
          end
        end
        file.write(csv_text)
      end
    end
  end
end