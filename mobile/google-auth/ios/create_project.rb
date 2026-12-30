require 'xcodeproj'
project = Xcodeproj::Project.new('VynGoogleIdentity.xcodeproj')
target = project.new_target(:framework, 'VynGoogleIdentity', :ios, '17.0')
file = project.main_group.new_file('VynGoogleIdentity.m')
target.add_file_references([file])
target.build_configurations.each do |c|
 c.build_settings['PRODUCT_BUNDLE_IDENTIFIER']='dev.ytm-rs.google-identity'
 c.build_settings['GENERATE_INFOPLIST_FILE']='YES'
 c.build_settings['CLANG_ENABLE_OBJC_ARC']='YES'
 c.build_settings['BUILD_LIBRARY_FOR_DISTRIBUTION']='YES'
 c.build_settings['SKIP_INSTALL']='NO'
 c.build_settings['SWIFT_VERSION']='5.0'
end
project.save
