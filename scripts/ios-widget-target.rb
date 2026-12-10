def add_macro_widget_target(project, app)
  widget = project.new_target(:app_extension, 'MacroWidget', :ios, '26.0')
  config_group = project.main_group.groups.find { |group| group.path == 'Config' }
  config_group.new_file('Widget-Info.plist')
  config_group.new_file('MacroWidget.entitlements')

  shared = project.main_group.new_file('MacroWidgetShared/WidgetNutritionSnapshot.swift')
  app.source_build_phase.add_file_reference(shared)
  widget.source_build_phase.add_file_reference(shared)
  source = project.main_group.new_file('MacroWidget/MacroCaloriesWidget.swift')
  widget.source_build_phase.add_file_reference(source)
  %w[HankenGrotesk-SemiBold.ttf JetBrainsMono-Medium.ttf HankenGrotesk-OFL.txt JetBrainsMono-OFL.txt].each do |font|
    path = "Macro/Resources/Fonts/#{font}"
    reference = project.files.find { |file| file.path == path } || project.main_group.new_file(path)
    widget.resources_build_phase.add_file_reference(reference)
  end

  app.build_configurations.each do |app_config|
    app_config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Config/MacroWidget.entitlements'
    config = widget.build_configurations.find { |candidate| candidate.name == app_config.name }
    config.base_configuration_reference = app_config.base_configuration_reference
    inherited = %w[CODE_SIGN_STYLE DEVELOPMENT_TEAM ENABLE_USER_SCRIPT_SANDBOXING IPHONEOS_DEPLOYMENT_TARGET
                   SWIFT_STRICT_CONCURRENCY SWIFT_VERSION TARGETED_DEVICE_FAMILY MARKETING_VERSION CURRENT_PROJECT_VERSION]
    config.build_settings.merge!(app_config.build_settings.select { |setting, _| inherited.include?(setting) })
    config.build_settings.merge!({
      'APPLICATION_EXTENSION_API_ONLY' => 'YES',
      'CODE_SIGN_ENTITLEMENTS' => 'Config/MacroWidget.entitlements',
      'GENERATE_INFOPLIST_FILE' => 'NO',
      'INFOPLIST_FILE' => 'Config/Widget-Info.plist',
      'LD_RUNPATH_SEARCH_PATHS' => '$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks',
      'PRODUCT_BUNDLE_IDENTIFIER' => '$(MACRO_BUNDLE_ID).widget',
      'SKIP_INSTALL' => 'YES'
    })
  end

  app.add_dependency(widget)
  embed = app.new_copy_files_build_phase('Embed App Extensions')
  embed.symbol_dst_subfolder_spec = :plug_ins
  embed.add_file_reference(widget.product_reference).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
  attributes = project.root_object.attributes['TargetAttributes'] ||= {}
  [app, widget].each do |target|
    properties = attributes[target.uuid] ||= {}
    capabilities = properties['SystemCapabilities'] ||= {}
    capabilities['com.apple.ApplicationGroups.iOS'] = { 'enabled' => 1 }
  end
end
