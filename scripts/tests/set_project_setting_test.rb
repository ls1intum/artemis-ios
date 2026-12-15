require 'fileutils'
require 'json'
require 'open3'
require 'tmpdir'
require 'rbconfig'

repository_root = File.expand_path('../..', __dir__)
script = File.join(repository_root, 'scripts/set-project-setting.rb')

def parse(path)
  JSON.parse(File.read(path).gsub(/,(\s*[}\]])/, '\1'))
end

def target_settings(path, name)
  parse(path).fetch('targets').find { |target| target['name'] == name }.fetch('build-settings')
end

def run(script, project, *arguments)
  Open3.capture3(RbConfig.ruby, script, *arguments, '--project', project)
end

def effective_setting(directory, target, configuration, key)
  output, = Open3.capture2('xcodebuild', '-showBuildSettings', '-project', File.join(directory, 'Artemis.xcodeproj'),
                           '-target', target, '-configuration', configuration, '-sdk', 'iphoneos', err: File::NULL)
  output[/^\s+#{Regexp.escape(key)} = (.*)$/, 1]
end

Dir.mktmpdir('artemis-project-setting') do |directory|
  FileUtils.cp_r(File.join(repository_root, 'Artemis.xcodeproj'), directory)
  FileUtils.cp_r(File.join(repository_root, 'Artemis'), directory)
  project = File.join(directory, 'Artemis.xcodeproj/project.xcproj')
  original = parse(project)

  _, error, status = run(script, project, 'CURRENT_PROJECT_VERSION', '202612151200')
  raise "project setting failed: #{error}" unless status.success?
  raise 'The project setting was not written' unless parse(project).fetch('build-settings')['CURRENT_PROJECT_VERSION'] == '202612151200'

  _, error, status = run(script, project, 'CODE_SIGN_STYLE', 'Manual', '--target', 'Artemis', '--config', 'Release')
  raise "target setting failed: #{error}" unless status.success?
  settings = target_settings(project, 'Artemis')
  raise 'The unconditioned value is still there and would win' if settings.key?('CODE_SIGN_STYLE')
  raise 'Release did not get the new value' unless settings['CODE_SIGN_STYLE[config=Release]'] == 'Manual'
  raise 'Debug lost its old value' unless settings['CODE_SIGN_STYLE[config=Debug]'] == 'Automatic'

  _, error, status = run(script, project, 'PROVISIONING_PROFILE_SPECIFIER', 'match AppStore x', '--target', 'Artemis', '--config', 'Release')
  raise "new target setting failed: #{error}" unless status.success?
  raise 'A new setting was not written for Release only' unless target_settings(project, 'Artemis').slice(
    'PROVISIONING_PROFILE_SPECIFIER[config=Release]', 'PROVISIONING_PROFILE_SPECIFIER'
  ) == { 'PROVISIONING_PROFILE_SPECIFIER[config=Release]' => 'match AppStore x' }

  _, error, status = run(script, project, 'CODE_SIGN_STYLE', 'Manual', '--target', 'NoSuchTarget')
  raise 'An unknown target was accepted' if status.success?
  raise "unknown target: unexpected message #{error}" unless error.include?('No target named NoSuchTarget')

  changed = parse(project)
  raise 'The edits changed the targets' unless changed.fetch('targets').map { |t| t['name'] } == original.fetch('targets').map { |t| t['name'] }
  raise 'The edits changed the configurations' unless changed.fetch('configurations') == original.fetch('configurations')

  # The rewritten file must still be one that Xcode reads, and with the values that were meant.
  if RUBY_PLATFORM.include?('darwin') && system('which xcodebuild > /dev/null 2>&1')
    {
      %w[Release CODE_SIGN_STYLE] => 'Manual',
      %w[Debug CODE_SIGN_STYLE] => 'Automatic',
      %w[Release PROVISIONING_PROFILE_SPECIFIER] => 'match AppStore x',
      %w[Debug CURRENT_PROJECT_VERSION] => '202612151200'
    }.each do |(configuration, key), expected|
      actual = effective_setting(directory, 'Artemis', configuration, key)
      raise "Xcode resolves #{key} for #{configuration} as #{actual.inspect}, expected #{expected}" unless actual == expected
    end
  end
end
puts 'Project setting cases passed.'
