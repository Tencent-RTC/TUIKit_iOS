Pod::Spec.new do |s|
  s.name         = 'TUILiveKit'
  s.version      = '{{VERSION}}'
  s.summary      = 'UIKit live streaming components powered by AtomicXCore.'
  s.homepage     = 'https://trtc.io/'
  s.license      = { :type => 'MIT' }
  s.author       = { 'trtc.io' => 'trtc.io' }
  s.platform     = :ios, '14.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.source       = { :http => '{{ZIP_URL}}', :sha256 => '{{SHA256}}' }
  s.source_files = 'Sources/TUILiveKit/**/*.swift'
  s.resource_bundles = {
    'TUILiveKitBundle' => ['Resources/**/*']
  }

  s.dependency 'AtomicXCore'
  s.dependency 'TXLiteAVSDK_Professional'
  s.dependency 'SnapKit', '~> 5.7'
  s.dependency 'TXIMSDK_Plus_iOS_XCFramework'
  s.dependency 'TUICore'
  s.dependency 'TCGiftPlayerKit'
  s.dependency 'Kingfisher'
end
