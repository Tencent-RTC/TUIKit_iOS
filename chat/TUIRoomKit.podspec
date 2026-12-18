# Local-only spec for chat/demo and chat/demo_mini.
# CocoaPods normally uses this file's parent as the :path pod's source root.
# For this spec only, use the sibling room/ in this installation's sandbox.
roomkit_spec_path = Pathname.new(File.expand_path(__FILE__))
roomkit_chat_dir = roomkit_spec_path.dirname
roomkit_demo_dirs = %w(demo demo_mini).map { |demo| roomkit_chat_dir + demo }
if defined?(Pod::Config) && roomkit_demo_dirs.any? { |dir| File.identical?(dir, Pod::Config.instance.installation_root) }
  roomkit_source_root = roomkit_chat_dir.parent + 'room'
  unless (roomkit_source_root + 'Sources').directory? &&
         (roomkit_source_root + 'Resources/TUIRoomKitIcons.xcassets').directory? &&
         (roomkit_source_root + 'Resources/TUIRoomKitLocalized.xcstrings').file?
    raise Pod::Informative, "TUIRoomKit sources or resources are missing from #{roomkit_source_root}"
  end

  roomkit_sandbox = Pod::Config.instance.sandbox
  unless roomkit_sandbox.instance_variable_defined?(:@chat_local_roomkit_source_root)
    roomkit_sandbox.singleton_class.prepend(Module.new do
      define_method(:pod_dir) do |name|
        if Pod::Specification.root_name(name) == 'TUIRoomKit' &&
           (local_spec = local_podspec(name)) && File.identical?(local_spec, roomkit_spec_path)
          roomkit_source_root
        else
          super(name)
        end
      end
    end)
    roomkit_sandbox.instance_variable_set(:@chat_local_roomkit_source_root, roomkit_source_root)
  end
end

Pod::Spec.new do |spec|
  spec.name = 'TUIRoomKit'
  spec.version = '0.1.0'
  spec.summary = 'UIKit meeting room components powered by AtomicXCore.'
  spec.homepage = 'https://github.com/Tencent-RTC/TUIKit_iOS'
  spec.license = { :type => 'MIT' }
  spec.author = 'Tencent RTC'
  spec.source = { :git => 'https://github.com/Tencent-RTC/TUIKit_iOS.git' }

  spec.platform = :ios, '14.0'
  spec.swift_version = '5.0'
  spec.static_framework = true
  spec.frameworks = 'ReplayKit'

  spec.source_files = 'Sources/**/*.swift'
  spec.dependency 'AtomicXCore'
  spec.dependency 'SnapKit'
  spec.resource_bundles = {
    'TUIRoomKitBundle' => ['Resources/TUIRoomKitIcons.xcassets', 'Resources/TUIRoomKitLocalized.xcstrings']
  }
end
