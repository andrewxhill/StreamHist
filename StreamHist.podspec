Pod::Spec.new do |s|
  s.platform = :ios
  s.ios.deployment_target = '10.0'
  s.name = "StreamHist"
  s.summary = "histogram everything"

  s.version = "0.1.0"

  s.license = { :type => "MIT", :file => "LICENSE" }
  s.author = { "Andrew Hill" => "andrew@set.gl" }
  s.homepage = "http://set.gl"
  s.source = { :git => "git@gitlab.com:weareset/StreamHist.git", :tag => "#{s.version}"}
  
  s.dependency 'RealmSwift'
  s.dependency 'SwiftLint'

  s.requires_arc = true
  s.source_files = "StreamHist/**/*.{swift}"
end

