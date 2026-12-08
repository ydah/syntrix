# frozen_string_literal: true

source "https://rubygems.org"

gemspec

gem "lrama", "0.8.0"
gem "rake", "~> 13.0"
gem "rspec", "~> 3.13"

prism_version = ENV["SYNTRIX_PRISM_VERSION"]
gem "prism", prism_version if prism_version && prism_version != "latest"
