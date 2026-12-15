#!/usr/bin/env ruby
# frozen_string_literal: true

require 'json'
require 'optparse'

# Writes one build setting into Artemis.xcodeproj/project.xcproj.
#
# The project file is in the format of Xcode 27, which the xcodeproj gem behind fastlane cannot read, and the
# xcodeproj tool of Apple does not exist in every Xcode that builds the app. The format is JSON with trailing commas,
# so Ruby's own parser is enough. The file is rewritten without them, which Xcode reads just as well; CI never commits it.
#
#   set-project-setting.rb KEY VALUE [--target NAME] [--config NAME] [--project PATH]
#
# Without --target the setting is written on the project, without --config it applies to every configuration. With
# --config it is written as KEY[config=NAME] and the other configurations keep the value they had.

options = { project: File.expand_path('../Artemis.xcodeproj/project.xcproj', __dir__) }
parser = OptionParser.new do |opts|
  opts.banner = 'Usage: set-project-setting.rb KEY VALUE [--target NAME] [--config NAME] [--project PATH]'
  opts.on('--target NAME') { |name| options[:target] = name }
  opts.on('--config NAME') { |name| options[:config] = name }
  opts.on('--project PATH') { |path| options[:project] = path }
end
arguments = parser.parse!(ARGV)
abort(parser.banner) unless arguments.length == 2
key, value = arguments

project = JSON.parse(File.read(options[:project]).gsub(/,(\s*[}\]])/, '\1'))
owner = project
if options[:target]
  owner = project.fetch('targets').find { |target| target['name'] == options[:target] }
  abort("error: No target named #{options[:target]} in #{options[:project]}.") if owner.nil?
end

settings = owner.fetch('build-settings')
if options[:config]
  # A conditioned key does not override an unconditioned one, so the old value moves to the other configurations.
  if settings.key?(key)
    previous = settings.delete(key)
    (project.fetch('configurations') - [options[:config]]).each { |name| settings["#{key}[config=#{name}]"] = previous }
  end
  key = "#{key}[config=#{options[:config]}]"
end
settings[key] = value
File.write(options[:project], "#{JSON.pretty_generate(project)}\n")
puts "Set #{key} to #{value}#{" on #{options[:target]}" if options[:target]}."
