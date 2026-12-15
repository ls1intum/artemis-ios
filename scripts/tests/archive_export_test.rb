require 'bundler/setup'
require 'fileutils'
require 'json'
require 'open3'
require 'tmpdir'
require 'rbconfig'

# Run each lane in a separate process so fixture warnings stay out of CI output
# and signing/action stubs cannot affect other cases.
if ARGV.first == '--run-fixture'
  require 'fastlane'
  require 'fastlane/helper/sh_helper'
  require 'fastlane/actions/sync_code_signing'

  ENV['GEM_PATH'] ||= Gem.path.join(File::PATH_SEPARATOR)
  ENV['GEM_HOME'] ||= File.join(Dir.tmpdir, 'artemis-fixture-gem-home')
  ENV['_ORIGINAL_GEM_PATH'] ||= 'artemis-fixture-original-gem-path'

  CredentialsManager::AppfileConfig.define_singleton_method(:try_fetch_value) do |key|
    { app_identifier: 'de.tum.cit.ase.artemis', team_id: 'FAKETEAM01' }.fetch(key)
  end

  class ArchiveExportLane
    UI = FastlaneCore::UI

    def initialize(path)
      @lanes = {}
      instance_eval(File.read(path), path)
    end

    def default_platform(*) = nil
    def desc(*) = nil
    def platform(_name, &block) = instance_eval(&block)
    def lane(name, &block) = @lanes[name] = block
    def setup_ci(*) = nil
    def api_key = { fixture: true }

    def match(options)
      Fastlane::Actions::SyncCodeSigningAction.define_profile_type(type: options.fetch(:type))
      Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::MATCH_PROVISIONING_PROFILE_MAPPING] =
        options.fetch(:app_identifier).to_h { |identifier| [identifier, "match AppStore #{identifier}"] }
    end

    # Like the sh of a Fastfile, which runs commands in the fastlane folder and not in the project root.
    def sh(*arguments, &block)
      Dir.chdir('fastlane') { Fastlane::Actions.sh_no_action(*arguments, log: true, &block) }
    end

    def run_build = instance_exec(&@lanes.fetch(:build))
  end

  ArchiveExportLane.new(ARGV.fetch(1)).run_build
  exit
end

repository_root = File.expand_path('../..', __dir__)
cases = {
  'success' => nil,
  'warning_stdout' => 'Build emitted 1 warning diagnostics.',
  'warning_stderr' => 'Build emitted 1 warning diagnostics.',
  'deprecation' => 'Build emitted 1 warning diagnostics.',
  'failure' => 'Archive export failed (exit 42).',
  'missing_ipa' => 'Expected one exported IPA, found 0.',
  'multiple_ipas' => 'Expected one exported IPA, found 2.',
  'missing_build_number' => 'BUILD_NUMBER must be set to the build number of this archive.',
  'archive_failure' => 'Archive failed (exit 65).'
}

def expected_release_settings
  {
    'Artemis' => 'de.tum.cit.ase.artemis',
    'ArtemisNotificationExtension' => 'de.tum.cit.ase.artemis.ArtemisNotificationExtension',
    'ArtemisWidgetExtension' => 'de.tum.cit.ase.artemis.ArtemisWidgetExtension'
  }.to_h do |target, identifier|
    [target, {
      'CODE_SIGN_STYLE[config=Release]' => 'Manual',
      'CODE_SIGN_STYLE[config=Debug]' => 'Automatic',
      'CODE_SIGN_IDENTITY[config=Release]' => 'iPhone Distribution',
      'PROVISIONING_PROFILE_SPECIFIER[config=Release]' => "match AppStore #{identifier}",
      'DEVELOPMENT_TEAM[config=Release]' => 'FAKETEAM01'
    }]
  end
end

def project_settings(path)
  project = JSON.parse(File.read(path).gsub(/,(\s*[}\]])/, '\1'))
  targets = project.fetch('targets').to_h { |target| [target.fetch('name'), target.fetch('build-settings')] }
  [targets, project.fetch('build-settings')]
end

Dir.mktmpdir('artemis-archive-export') do |root|
  cases.each do |mode, expected_error|
    directory = File.join(root, mode, 'workspace with spaces')
    %w[fastlane scripts tools build Artemis.xcodeproj].each { |path| FileUtils.mkdir_p(File.join(directory, path)) }
    FileUtils.cp(File.join(repository_root, 'fastlane/Fastfile'), File.join(directory, 'fastlane/Fastfile'))
    FileUtils.cp(File.join(repository_root, 'scripts/check-build-warnings.rb'), File.join(directory, 'scripts/check-build-warnings.rb'))
    FileUtils.cp(File.join(repository_root, 'scripts/set-project-setting.rb'), File.join(directory, 'scripts/set-project-setting.rb'))
    FileUtils.cp(File.join(repository_root, 'scripts/xcodebuild-with-diagnostics.sh'), File.join(directory, 'scripts/xcodebuild-with-diagnostics.sh'))
    FileUtils.cp(File.join(repository_root, 'Artemis.xcodeproj/project.xcproj'), File.join(directory, 'Artemis.xcodeproj/project.xcproj'))
    File.write(File.join(directory, 'build/App.ipa'), 'stale IPA')
    tools = File.join(directory, 'tools')
    FileUtils.ln_s(RbConfig.ruby, File.join(tools, 'ruby'))
    archiver = File.join(tools, 'xcodebuild')
    File.write(archiver, <<~'ARCHIVER')
      #!/usr/bin/env ruby
      require 'fileutils'
      expected = { '-scheme' => 'Artemis', '-configuration' => 'Release', '-destination' => 'generic/platform=iOS' }
      abort 'Expected a clean archive' unless ARGV.first(2) == %w[clean archive]
      args = Hash[ARGV.drop(2).reject { |argument| argument.start_with?('-skip') }.each_slice(2).to_a]
      expected.each { |flag, value| abort "Wrong #{flag}: #{args[flag].inspect}" unless args[flag] == value }
      # The command runs in the fastlane folder, so a path relative to the project root would not be found.
      root = File.realpath(File.expand_path('..', Dir.pwd))
      { '-project' => 'Artemis.xcodeproj', '-derivedDataPath' => '.DerivedData', '-clonedSourcePackagesDirPath' => '.SwiftPackages' }.each do |flag, name|
        path = args[flag].to_s
        abort "#{flag} is not absolute: #{path.inspect}" unless path.start_with?('/')
        abort "Wrong #{flag}: #{path}" unless File.basename(path) == name && File.realpath(File.dirname(path)) == root
      end
      abort 'Missing macro and plugin validation skips' unless (%w[-skipMacroValidation -skipPackagePluginValidation] - ARGV).empty?
      abort 'NSUnbufferedIO was not set' unless ENV['NSUnbufferedIO'] == 'YES'
      puts 'archive stdout diagnostic'
      warn 'archive stderr diagnostic'
      if ENV.fetch('ARTEMIS_EXPORT_MODE') == 'archive_failure'
        warn 'error: fixture archive failure'
        exit 65
      end
      archive = args.fetch('-archivePath')
      abort 'Archive path lost spaces' unless File.basename(archive) == 'Artemis.xcarchive'
      FileUtils.mkdir_p(archive)
      File.write(File.join(archive, 'Info.plist'), 'fixture archive')
      puts '** ARCHIVE SUCCEEDED **'
    ARCHIVER
    File.chmod(0755, archiver)
    exporter = File.join(tools, 'xcrun')
    File.write(exporter, <<~'EXPORTER')
      #!/usr/bin/env ruby
      contaminated = %w[RUBYLIB RUBYOPT BUNDLE_BIN_PATH _ORIGINAL_GEM_PATH BUNDLE_GEMFILE GEM_HOME GEM_PATH].select { |name| ENV.key?(name) }
      abort "Ruby environment leaked into exporter: #{contaminated.join(', ')}" unless contaminated.empty?
      ENV['BUNDLE_GEMFILE'] = ENV.fetch('ARTEMIS_FIXTURE_GEMFILE')
      # Ruby 4 may preload bundler/setup before the fixture restores its Gemfile.
      require 'bundler'
      Bundler.setup
      abort 'Fixture bundle did not activate plist' unless Gem.loaded_specs.key?('plist')
      require 'plist'
      require 'fileutils'
      abort 'Unexpected xcrun tool' unless ARGV.shift == 'xcodebuild'
      abort 'Expected archive export' unless ARGV.shift == '-exportArchive'
      args = Hash[ARGV.each_slice(2).to_a]
      abort 'Wrong exporter arguments' unless args.keys.sort == %w[-archivePath -exportOptionsPlist -exportPath].sort
      abort 'Archive path lost spaces' unless File.file?(File.join(args.fetch('-archivePath'), 'Info.plist'))
      plist = Plist.parse_xml(args.fetch('-exportOptionsPlist'))
      abort 'Deprecated export method' unless plist.fetch('method') == 'app-store-connect'
      abort 'Export destination could upload' unless plist.fetch('destination') == 'export'
      abort 'Manual signing lost' unless plist.fetch('signingStyle') == 'manual'
      abort 'Wrong team' unless plist.fetch('teamID') == 'FAKETEAM01'
      profiles = {
        'de.tum.cit.ase.artemis' => 'match AppStore de.tum.cit.ase.artemis',
        'de.tum.cit.ase.artemis.ArtemisNotificationExtension' => 'match AppStore de.tum.cit.ase.artemis.ArtemisNotificationExtension',
        'de.tum.cit.ase.artemis.ArtemisWidgetExtension' => 'match AppStore de.tum.cit.ase.artemis.ArtemisWidgetExtension'
      }
      abort 'Profile mappings changed' unless plist.fetch('provisioningProfiles') == profiles
      puts 'exporter stdout diagnostic'
      warn 'exporter stderr diagnostic'
      mode = ENV.fetch('ARTEMIS_EXPORT_MODE')
      if mode == 'failure'
        warn 'error: fixture exporter failure'
        exit 42
      end
      puts 'warning: fixture export warning on stdout' if mode == 'warning_stdout'
      warn 'warning: fixture export warning on stderr' if mode == 'warning_stderr'
      puts 'Command line name app-store is deprecated. Use app-store-connect instead.' if mode == 'deprecation'
      FileUtils.mkdir_p(args.fetch('-exportPath'))
      File.write(File.join(args.fetch('-exportPath'), 'Artemis.ipa'), 'fresh IPA') unless mode == 'missing_ipa'
      File.write(File.join(args.fetch('-exportPath'), 'Unexpected.ipa'), 'unexpected IPA') if mode == 'multiple_ipas'
    EXPORTER
    File.chmod(0755, exporter)
    env = {
      'PATH' => "#{tools}:#{ENV.fetch('PATH')}",
      'BUNDLE_GEMFILE' => File.join(repository_root, 'Gemfile'),
      'ARTEMIS_FIXTURE_GEMFILE' => File.join(repository_root, 'Gemfile'),
      'ARTEMIS_EXPORT_MODE' => mode
    }
    env['BUILD_NUMBER'] = '202612151200' unless mode == 'missing_build_number'
    output, error, status = Open3.capture3(env, RbConfig.ruby, File.expand_path(__FILE__), '--run-fixture',
                                         File.join(directory, 'fastlane/Fastfile'), chdir: directory)
    ipa = File.join(directory, 'build/App.ipa')
    if expected_error
      raise "#{mode}: failure was accepted" if status.success?
      raise "#{mode}: unrelated failure: #{output}#{error}" unless "#{output}#{error}".include?(expected_error)
      # A missing build number and a failed archive stop the lane before the IPA cleanup, so only later failures remove it.
      raise "#{mode}: stale or failed IPA artifact retained" if File.exist?(ipa) && !%w[missing_build_number archive_failure].include?(mode)
    else
      raise "#{mode}: export failed: #{output}#{error}" unless status.success?
      raise 'Missing or stale final IPA' unless File.read(ipa) == 'fresh IPA'
    end
    targets, project = project_settings(File.join(directory, 'Artemis.xcodeproj/project.xcproj'))
    if mode == 'missing_build_number'
      raise "#{mode}: the build number was written anyway" unless project['CURRENT_PROJECT_VERSION'] == '1'
      next
    end
    expected_release_settings.each do |name, expected|
      actual = targets.fetch(name).slice(*expected.keys)
      raise "#{mode}: #{name} signing is #{actual}, expected #{expected}" unless actual == expected
    end
    raise "#{mode}: build number is #{project['CURRENT_PROJECT_VERSION']}" unless project['CURRENT_PROJECT_VERSION'] == '202612151200'
    unsigned = targets.fetch('ArtemisKitTestHost').keys.grep(/PROVISIONING|CODE_SIGN_IDENTITY/)
    raise "#{mode}: a target that is not archived got signing settings: #{unsigned}" unless unsigned.empty?
    archive_log = File.read(File.join(directory, 'build/app-logs/archive.log'))
    %w[stdout stderr].each do |stream|
      raise "#{mode}: #{stream} missing from archive log" unless archive_log.include?("archive #{stream} diagnostic")
    end
    next if mode == 'archive_failure'

    log = File.read(File.join(directory, 'build/app-logs/export.log'))
    raise "#{mode}: stdout missing from export log" unless log.include?('exporter stdout diagnostic')
    raise "#{mode}: stderr missing from export log" unless log.include?('exporter stderr diagnostic')
  end
end
puts "#{cases.length} archive export cases passed."
