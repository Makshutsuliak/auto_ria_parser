# frozen_string_literal: true

require "rake"
require "rbconfig"

task default: :run

desc "Запуск парсера Auto.ria"
task :run do
  ruby_bin = RbConfig.ruby
  main_file = File.expand_path("main.rb", __dir__)
  sh "\"#{ruby_bin}\" \"#{main_file}\""
end