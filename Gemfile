# frozen_string_literal: true

source 'https://rubygems.org'

ruby '~> 3'

# Hello! This is where you manage which Jekyll version is used to run.
# When you want to use a different version, change it below, save the
# file and run `bundle install`. Run Jekyll with `bundle exec`, like so:
#
#     bundle exec jekyll serve
#
# This will help ensure the proper Jekyll version is running.
# Happy Jekylling!

gem 'jekyll', '~> 4.4'
gem 'kramdown'
gem 'kramdown-parser-gfm'

# No longer bundled with Ruby (3.0+), but still used to serve the site locally and in specs.
gem 'webrick'

# No longer a default gem as of Ruby 3.4. Liquid 4 (required by Jekyll 4) needs it
# but doesn't declare it, so nothing else guarantees it's installed.
gem 'bigdecimal'

# Used for syncing content with aws
# aws.cs10.org is a backup site
# gem "s3_website"

# This is the default theme for new Jekyll sites. You may change this to anything you like.
# gem "minima"

# If you want to use GitHub Pages, remove the "gem "jekyll"" above and
# uncomment the line below. To upgrade, run `bundle update github-pages`.
# gem "github-pages", group: :jekyll_plugins

# If you have any plugins, put them here!
group :jekyll_plugins do
  gem 'jekyll-feed'
  gem 'jekyll-github-metadata', '~> 2.16'
  gem 'jekyll-redirect-from'
  gem 'jekyll-seo-tag'
  gem 'jekyll-sitemap'
end

group :development, :test do
  gem 'axe-core-capybara'
  gem 'axe-core-rspec'
  gem 'capybara'
  gem 'capybara-screenshot'
  gem 'rack'
  gem 'rackup'
  gem 'rspec'
  gem 'selenium-webdriver'
end
