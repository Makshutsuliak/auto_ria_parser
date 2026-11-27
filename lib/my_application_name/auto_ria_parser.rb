# frozen_string_literal: true

module MyApplicationName
  class AutoRiaParser
    DEFAULT_USER_AGENT =
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) " \
      "AppleWebKit/537.36 (KHTML, like Gecko) " \
      "Chrome/131.0.0.0 Safari/537.36"

    DATE_KEYS = %w[
      addDate add_date createdAt created_at publishedAt published_at
      dateAdd date_add postedAt posted_at updateDate updatedAt date
    ].freeze

    FAVORITES_KEYS = %w[
      favoritesCount favorites_count bookmarksCount bookmarks_count
      inFavorites in_favorites favCount fav_count likesCount likes_count
      favorites bookmarks
    ].freeze

    MILEAGE_KEYS = %w[
      race raceInt mileage odometer run runKm run_km
    ].freeze

    ENGINE_KEYS = %w[
      engine engineVolume engine_volume volume fuelName fuel_name
      engineCapacity engine_capacity
    ].freeze

    GEARBOX_KEYS = %w[
      gearbox gearboxName gearbox_name transmission transmissionName
      transmission_name kpp
    ].freeze

    LOCALITY_KEYS = %w[
      cityName city_name locality localityName settlement city regionName
    ].freeze

    def initialize(settings)
      @base_url = settings.fetch(:base_url)
      @max_price_usd = Float(settings.fetch(:max_price_usd, 1000))
      @max_pages = Integer(settings.fetch(:max_pages, 10))
      @start_page = Integer(settings.fetch(:start_page, 0))
      @delay_seconds = Float(settings.fetch(:delay_seconds, 1.5))
      @regions = settings.fetch(:regions, {})
      @timeout = Integer(settings.fetch(:timeout, 15))
      @uah_per_usd = Float(settings.fetch(:uah_per_usd, 41.5))
      @debug = settings.fetch(:debug, false)
    end

    def fetch_listings
      collected = []
      seen_urls = {}

      end_page = @start_page + @max_pages - 1

      (@start_page..end_page).each do |page|
        url = build_page_url(page)
        puts "  [Parser] Сторінка #{page}: #{url}"

        html = fetch_html(url)
        break if html.nil?

        html = normalize_utf8(html)
        log_debug("HTML bytes: #{html.bytesize}, title: #{extract_title(html).inspect}")

        if captcha_page?(html)
          warn "  [Parser] Виявлено ознаки CAPTCHA / антибот-сторінки."
          break
        end

        page_items = parse_page(html)
        if page_items.empty? && page > @start_page
          puts "  [Parser] На сторінці #{page} більше немає збігів за областю та ціною."
          break
        end

        page_items.each do |item|
          next if seen_urls[item[:url]]

          seen_urls[item[:url]] = true
          collected << item
        end

        sleep(@delay_seconds) if page < end_page
      end

      collected
    end

    private

    def normalize_utf8(str)
      s = str.to_s.dup
      if s.encoding == Encoding::UTF_8
        s.valid_encoding? ? s : s.scrub("")
      else
        s.force_encoding("UTF-8")
        s.valid_encoding? ? s : s.encode("UTF-8", invalid: :replace, undef: :replace, replace: "")
      end
    rescue StandardError
      s.force_encoding("UTF-8").scrub("")
    end

    def log_debug(message)
      puts "    [DEBUG] #{normalize_utf8(message)}" if @debug
    end

    def clean_text(str)
      normalize_utf8(str).gsub("\u00A0", " ").gsub(/\s+/, " ").strip
    end

    def extract_title(html)
      title_el = Nokogiri::HTML(html).at_css("title")
      title_el ? clean_text(title_el.text) : nil
    end

    def build_page_url(page)
      uri = URI.parse(@base_url)
      params = URI.decode_www_form(uri.query.to_s)
      params.reject! { |k, _| k == "page" }
      params << ["page", page.to_s]
      uri.query = URI.encode_www_form(params)
      uri.to_s
    end

    def fetch_html(url, redirects_left = 3)
      uri = URI.parse(url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == "https")
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER
      http.open_timeout = @timeout
      http.read_timeout = @timeout

      request = Net::HTTP::Get.new(uri.request_uri)
      request["User-Agent"] = DEFAULT_USER_AGENT
      request["Accept"] = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
      request["Accept-Language"] = "uk-UA,uk;q=0.9,en-US;q=0.8,en;q=0.7"
      request["Referer"] = "https://auto.ria.com/uk/search/"

      response = http.request(request)
      log_debug("HTTP #{response.code} (#{response.class})")

      case response
      when Net::HTTPSuccess
        normalize_utf8(response.body.to_s)
      when Net::HTTPRedirection
        location = normalize_utf8(response["location"].to_s)
        log_debug("Redirect -> #{location}")
        return nil if redirects_left <= 0 || location.empty?

        next_url = URI.join(url, location).to_s
        return nil if next_url.downcase.include?("captcha")

        fetch_html(next_url, redirects_left - 1)
      else
        warn "  [Parser] HTTP #{response.code} при запиті #{url}"
        nil
      end
    rescue StandardError => e
      warn "  [Parser] Помилка мережевого запиту (#{url}): #{normalize_utf8(e.message)}"
      nil
    end

    def captcha_page?(html)
      text = normalize_utf8(html).downcase
      text.include?("g-recaptcha") || text.include?("cf-challenge") || text.include?("captcha")
    end

    def parse_page(html)
      doc = Nokogiri::HTML(html)
      scripts = doc.css("script")
      log_debug("Усього <script> тегів: #{scripts.size}")

      items = []
      seen = {}

      pinia_items = extract_from_pinia(scripts)
      pinia_items.each do |item|
        next if seen[item[:url]]

        seen[item[:url]] = true
        items << item
      end
      log_debug("Знайдено у __PINIA__ після фільтрів: #{pinia_items.size}")

      url_items = extract_from_urls_context(html)
      url_items.each do |item|
        next if seen[item[:url]]

        seen[item[:url]] = true
        items << item
      end
      log_debug("Знайдено за контекстом URL після фільтрів: #{url_items.size}")

      log_debug("Відібрано на сторінці: #{items.size}")
      items
    end

    def extract_from_pinia(scripts)
      pinia_script = scripts.find { |sc| normalize_utf8(sc.text).include?("window.__PINIA__") }
      return [] unless pinia_script

      text = normalize_utf8(pinia_script.text)
      match = text.match(/window\.__PINIA__\s*=\s*(\{.*\})\s*;?\s*\z/m)
      return [] unless match

      data = JSON.parse(match[1])
      raw_candidates = []
      walk_pinia_objects(data, raw_candidates)

      filtered = []
      raw_candidates.each do |cand|
        text_blob = normalize_utf8(cand[:hash].to_json)
        region = detect_region(text_blob)
        price_usd = extract_price_from_hash(cand[:hash], text_blob)

        next unless region
        next if price_usd.nil? || price_usd > @max_price_usd

        title = (cand[:hash]["title"] || cand[:hash]["markName"] || cand[:hash]["modelName"] || extract_title_from_slug(cand[:url])).to_s
        published_at = extract_date_from_hash(cand[:hash]) || extract_date_from_text(text_blob)
        favorites_count = extract_favorites_from_hash(cand[:hash]) || extract_favorites_from_text(text_blob)
        mileage = extract_mileage_from_hash(cand[:hash]) || extract_mileage_from_text(text_blob)
        engine = extract_engine_from_hash(cand[:hash]) || extract_engine_from_text(text_blob)
        gearbox = extract_gearbox_from_hash(cand[:hash]) || extract_gearbox_from_text(text_blob)
        locality = extract_locality_from_hash(cand[:hash], region) || extract_locality_from_text(text_blob, region)

        filtered << {
          title: clean_text(title),
          price_usd: price_usd.round(2),
          region: region,
          locality: locality,
          mileage: mileage,
          engine: engine,
          gearbox: gearbox,
          published_at: published_at,
          favorites_count: favorites_count,
          url: cand[:url]
        }
      end

      filtered
    rescue JSON::ParserError => e
      log_debug("Не вдалося розпарсити __PINIA__ JSON: #{e.message}")
      []
    end

    def walk_pinia_objects(obj, collected)
      case obj
      when Array
        obj.each { |el| walk_pinia_objects(el, collected) }
      when Hash
        url = extract_url_from_hash(obj)
        collected << { url: url, hash: obj } if url
        obj.each_value { |v| walk_pinia_objects(v, collected) }
      end
    end

    def extract_url_from_hash(hash)
      %w[url link linkToView autoUrl shareLink].each do |key|
        val = hash[key]
        next unless val.is_a?(String) && !val.empty?

        if val.include?("auto.ria.com") || val.start_with?("/auto/", "/uk/auto/", "auto_")
          return URI.join("https://auto.ria.com", val).to_s
        end
      end
      nil
    end

    def extract_price_from_hash(hash, text_blob)
      %w[USD priceUSD price_usd price].each do |key|
        val = hash[key]
        next if val.nil?

        num = Float(val.to_s.gsub(/[^\d.]/, ""))
        return num if num > 0
      rescue ArgumentError
        next
      end

      extract_price_from_text(text_blob)
    end

    def extract_mileage_from_hash(hash)
      MILEAGE_KEYS.each do |key|
        val = hash[key]
        next if val.nil?

        str = clean_text(val.to_s)
        next if str.empty?

        return str.match?(/км/i) ? str : "#{str} тис. км" if str.match?(/\A\d+\z/)
        return str if str.match?(/км/i)
      end

      hash.each_value do |val|
        next unless val.is_a?(Hash)

        nested = extract_mileage_from_hash(val)
        return nested if nested
      end

      nil
    end

    def extract_mileage_from_text(text)
      cleaned = normalize_utf8(text)
      return nil if cleaned.empty?

      match = cleaned.match(/(\d[\d\s.,]{0,10}\s*тис\.\s*км|\d[\d\s.,]{0,10}\s*км)/i)
      match ? clean_text(match[1]) : nil
    end

    def extract_engine_from_hash(hash)
      ENGINE_KEYS.each do |key|
        val = hash[key]
        next if val.nil?

        str = clean_text(val.to_s)
        next if str.empty?

        return str if str.match?(/л\b|см³|бензин|дизель|гібрид|електро/i) || str.match?(/\A\d\.\d\z/)
      end

      hash.each_value do |val|
        next unless val.is_a?(Hash)

        nested = extract_engine_from_hash(val)
        return nested if nested
      end

      nil
    end

    def extract_engine_from_text(text)
      cleaned = normalize_utf8(text)
      return nil if cleaned.empty?

      vol_fuel = cleaned.match(/(\d\.\d\s*л(?:\s*[,·\/-]\s*(?:Бензин|Дизель|Гібрид|Газ\/Бензин|Електро))?)/i)
      return clean_text(vol_fuel[1]) if vol_fuel

      cap_match = cleaned.match(/(\d{3,4}\s*см³)/i)
      return clean_text(cap_match[1]) if cap_match

      fuel_match = cleaned.match(/\b(Бензин|Дизель|Гібрид|Газ\/Бензин|Електро)\b/i)
      fuel_match ? clean_text(fuel_match[1]) : nil
    end

    def extract_gearbox_from_hash(hash)
      GEARBOX_KEYS.each do |key|
        val = hash[key]
        next if val.nil?

        str = clean_text(val.to_s)
        next if str.empty?

        return str if str.match?(/ручна|механіка|автомат|варіатор|робот|типтронік/i)
      end

      hash.each_value do |val|
        next unless val.is_a?(Hash)

        nested = extract_gearbox_from_hash(val)
        return nested if nested
      end

      nil
    end

    def extract_gearbox_from_text(text)
      cleaned = normalize_utf8(text)
      return nil if cleaned.empty?

      manual_match = cleaned.match(/(Ручна\s*\/\s*Механіка|Ручна|Механіка)/i)
      return clean_text(manual_match[1]) if manual_match

      auto_match = cleaned.match(/\b(Автомат|Варіатор|Робот|Типтронік)\b/i)
      auto_match ? clean_text(auto_match[1]) : nil
    end

    def extract_locality_from_hash(hash, region)
      LOCALITY_KEYS.each do |key|
        val = hash[key]
        next unless val.is_a?(String)

        str = clean_text(val)
        next if str.empty?
        next if str.downcase.include?("область")

        return str
      end

      hash.each_value do |val|
        next unless val.is_a?(Hash)

        nested = extract_locality_from_hash(val, region)
        return nested if nested
      end

      extract_locality_from_text(normalize_utf8(hash.to_json), region)
    end

    def extract_locality_from_text(text, region)
      cleaned = normalize_utf8(text)
      return nil if cleaned.empty?

      keywords = @regions[region]
      return nil unless keywords.is_a?(Array)

      city_candidates = keywords.reject { |kw| kw.to_s.downcase.include?("область") }
      lowered = cleaned.downcase

      matched_kw = city_candidates.find { |kw| lowered.include?(kw.to_s.downcase) }
      return nil unless matched_kw

      orig_match = cleaned.match(/\b(#{Regexp.escape(matched_kw.to_s)})\b/i)
      orig_match ? orig_match[1] : matched_kw.to_s.capitalize
    end

    def extract_date_from_hash(hash)
      DATE_KEYS.each do |key|
        val = hash[key]
        next if val.nil? || val.to_s.strip.empty?

        formatted = normalize_date_value(val)
        return formatted if formatted
      end

      hash.each_value do |val|
        next unless val.is_a?(Hash)

        nested = extract_date_from_hash(val)
        return nested if nested
      end

      nil
    end

    def extract_favorites_from_hash(hash)
      FAVORITES_KEYS.each do |key|
        val = hash[key]
        next if val.nil?

        if val.is_a?(Integer) || val.is_a?(Float)
          return val.to_i if val >= 0
        elsif val.is_a?(String) && val.strip.match?(/\A\d+\z/)
          return val.strip.to_i
        elsif val.is_a?(Array)
          return val.size
        elsif val.is_a?(Hash)
          count_val = val["count"] || val["total"] || val["value"]
          return count_val.to_i if count_val && count_val.to_s.match?(/\A\d+\z/)
        end
      end

      hash.each_value do |val|
        next unless val.is_a?(Hash)

        nested = extract_favorites_from_hash(val)
        return nested if nested
      end

      nil
    end

    def normalize_date_value(val)
      if val.is_a?(Integer) || (val.is_a?(String) && val.strip.match?(/\A\d{10,13}\z/))
        num = val.to_i
        ts = num > 9_999_999_999 ? (num / 1000.0) : num.to_f
        return Time.at(ts).utc.iso8601
      end

      str = clean_text(val.to_s)
      return nil if str.empty?

      Time.parse(str).iso8601
    rescue StandardError
      str
    end

    def extract_date_from_text(text)
      cleaned = normalize_utf8(text)
      return nil if cleaned.empty?

      iso_match = cleaned.match(/\b(20\d{2}-\d{2}-\d{2}(?:[T\s]\d{2}:\d{2}(?::\d{2})?(?:Z|[+-]\d{2}:?\d{2})?)?)\b/)
      return iso_match[1] if iso_match

      dmy_match = cleaned.match(/\b(\d{2}[.\-\/]\d{2}[.\-\/]20\d{2}(?:\s+\d{2}:\d{2})?)\b/)
      return dmy_match[1] if dmy_match

      nil
    end

    def extract_favorites_from_text(text)
      cleaned = normalize_utf8(text)
      return nil if cleaned.empty?

      key_match = cleaned.match(/"(?:favoritesCount|favorites_count|bookmarksCount|bookmarks_count|inFavorites|in_favorites|favCount)"\s*:\s*(\d+)/i)
      return key_match[1].to_i if key_match

      text_match = cleaned.match(/(?:в\s+обраному|обраних|в\s+избранном|избранных)[:\s]+(\d+)/i)
      return text_match[1].to_i if text_match

      nil
    end

    def extract_from_urls_context(html)
      unescaped_html = normalize_utf8(html).gsub('\\/', "/")

      raw_urls = unescaped_html.scan(%r{https?://(?:www\.)?auto\.ria\.com/(?:uk/)?(?:auto_|newauto/)[^\s"'<>\\]+})
      rel_urls = unescaped_html.scan(%r{/(?:uk/)?(?:auto_|newauto/auto-)[^\s"'<>\\]+})
      all_urls = (raw_urls + rel_urls.map { |u| URI.join("https://auto.ria.com", u).to_s }).uniq

      log_debug("Усього унікальних URL авто у HTML/скриптах: #{all_urls.size}")

      items = []
      seen = {}

      all_urls.each do |car_url|
        next if seen[car_url]

        car_id = car_url[/(\d{5,})\.html\z/, 1]
        snippet = build_fast_snippet(unescaped_html, car_url, car_id)
        next if snippet.empty?

        region = detect_region(snippet)
        next unless region

        price_usd = extract_price_from_text(snippet)
        next if price_usd.nil? || price_usd > @max_price_usd

        seen[car_url] = true
        items << {
          title: extract_title_from_slug(car_url),
          price_usd: price_usd.round(2),
          region: region,
          locality: extract_locality_from_text(snippet, region),
          mileage: extract_mileage_from_text(snippet),
          engine: extract_engine_from_text(snippet),
          gearbox: extract_gearbox_from_text(snippet),
          published_at: extract_date_from_text(snippet),
          favorites_count: extract_favorites_from_text(snippet),
          url: car_url
        }
      end

      items
    end

    def build_fast_snippet(unescaped_html, car_url, car_id)
      token = car_url.sub(%r{\Ahttps?://(?:www\.)?auto\.ria\.com}, "")
      candidates = []

      search_from = 0
      while candidates.size < 4 && (pos = unescaped_html.index(token, search_from))
        candidates << pos
        search_from = pos + token.length
      end

      if candidates.empty? && car_id
        id_token = "\"#{car_id}\""
        search_from = 0
        while candidates.size < 4 && (pos = unescaped_html.index(id_token, search_from))
          candidates << pos
          search_from = pos + id_token.length
        end
      end

      return "" if candidates.empty?

      best_chunk = ""
      best_score = -1

      candidates.each do |idx|
        left = [idx - 2200, 0].max
        right = [idx + token.length + 3200, unescaped_html.length - 1].min
        chunk = unescaped_html[left..right].to_s

        if (next_url_idx = chunk.index(%r{https?://(?:www\.)?auto\.ria\.com/(?:uk/)?(?:auto_|newauto/)}, token.length + 900))
          chunk = chunk[0...next_url_idx]
        end

        score = 0
        score += 2 if chunk.match?(/\$|грн|"USD"/i)
        score += 2 if detect_region(chunk)
        score += 1 if chunk.match?(/км|тис\./i)
        score += 1 if chunk.match?(/бензин|дизель|гібрид|газ|механіка|автомат/i)

        if score > best_score
          best_score = score
          best_chunk = chunk
        end
      end

      best_chunk.gsub("\u00A0", " ")
    end

    def extract_single_car_json(unescaped_html, car_url, car_id)
      search_token = car_url.sub(%r{\Ahttps?://(?:www\.)?auto\.ria\.com}, "")
      pos = unescaped_html.index(search_token) || (car_id && unescaped_html.index("\"#{car_id}\""))
      return "" unless pos

      left = pos
      depth = 0
      target_depth = 2
      min_left = [pos - 3500, 0].max

      while left > min_left
        left -= 1
        ch = unescaped_html[left]
        if ch == "}"
          depth += 1
        elsif ch == "{"
          if depth == 0
            target_depth -= 1
            break if target_depth <= 0
          else
            depth -= 1
          end
        end
      end

      right = left
      brace_balance = 0
      in_string = false
      escape = false
      max_right = [left + 5000, unescaped_html.length - 1].min

      while right <= max_right
        ch = unescaped_html[right]
        if escape
          escape = false
        elsif ch == "\\" && in_string
          escape = true
        elsif ch == '"'
          in_string = !in_string
        elsif !in_string
          if ch == "{"
            brace_balance += 1
          elsif ch == "}"
            brace_balance -= 1
            break if brace_balance == 0
          end
        end
        right += 1
      end

      raw_slice = unescaped_html[left..right].to_s
      other_ids = raw_slice.scan(/auto_[a-z0-9-]+_(\d{5,})\.html/i).flatten.uniq
      return extract_tight_car_json(unescaped_html, pos, car_id) if car_id && other_ids.size > 1

      clean_text(raw_slice)
    end

    def extract_tight_car_json(unescaped_html, pos, car_id)
      left = pos
      depth = 0
      min_left = [pos - 1800, 0].max

      while left > min_left
        left -= 1
        ch = unescaped_html[left]
        if ch == "}"
          depth += 1
        elsif ch == "{"
          break if depth == 0

          depth -= 1
        end
      end

      right = left
      brace_balance = 0
      in_string = false
      escape = false
      max_right = [left + 2500, unescaped_html.length - 1].min

      while right <= max_right
        ch = unescaped_html[right]
        if escape
          escape = false
        elsif ch == "\\" && in_string
          escape = true
        elsif ch == '"'
          in_string = !in_string
        elsif !in_string
          if ch == "{"
            brace_balance += 1
          elsif ch == "}"
            brace_balance -= 1
            break if brace_balance == 0
          end
        end
        right += 1
      end

      slice = unescaped_html[left..right].to_s
      return "" if car_id && !slice.include?(car_id)

      clean_text(slice)
    end

    def extract_title_from_slug(url)
      slug = url.split("/").last.to_s.sub(/\.html\z/, "")
      slug.empty? ? "Автомобіль" : slug.tr("-_", " ").capitalize
    end

    def detect_region(text)
      lowered = normalize_utf8(text).downcase
      @regions.each do |region_name, keywords|
        next unless keywords.is_a?(Array)

        return region_name if keywords.any? { |kw| lowered.include?(normalize_utf8(kw).downcase) }
      end
      nil
    end

    def extract_price_from_text(text)
      cleaned = normalize_utf8(text)
      return nil if cleaned.empty?

      usd_match = cleaned.match(/(\d[\d\s]{0,10})\s*\$/) || cleaned.match(/"USD"\s*:\s*(\d+(?:\.\d+)?)/i)
      if usd_match
        digits = usd_match[1].gsub(/\s+/, "")
        return Float(digits)
      end

      uah_match = cleaned.match(/(\d[\d\s]{0,10})\s*грн/i)
      if uah_match
        uah = Float(uah_match[1].gsub(/\s+/, ""))
        return uah / @uah_per_usd
      end

      nil
    rescue ArgumentError
      nil
    end
  end
end