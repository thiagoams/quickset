#!/usr/bin/env ruby
# frozen_string_literal: true

# Adds the QuickSet Clip App Clip target to QuickSet Watch.xcodeproj (Path B).
# Safe to re-run: skips if "QuickSet Clip" already exists.

require "xcodeproj"
require "pathname"
require "fileutils"

ROOT = Pathname.new(__dir__).parent.expand_path
PROJECT_PATH = ROOT + "QuickSet Watch.xcodeproj"
CLIP_DIR = ROOT + "Clip"

MAIN_TARGET_NAME = "QuickSet"
CLIP_TARGET_NAME = "QuickSet Clip"
MAIN_BUNDLE_ID = "com.thiagoaugusto.gymset"
CLIP_BUNDLE_ID = "#{MAIN_BUNDLE_ID}.Clip"
TEAM = "5P392Z359U"
DEPLOYMENT = "26.0"

CLIP_SWIFT = %w[
  ClipApp.swift
  ClipCharacter.swift
  ClipDemoRoutine.swift
  ClipFinishView.swift
  ClipPreferenceShim.swift
  ClipSessionStore.swift
  ClipSessionView.swift
]

SHARED_SOURCES = [
  ["App/Models.swift", "Models.swift"],
  ["App/RestTimerManager.swift", "RestTimerManager.swift"],
  ["Watch/Color+Brand.swift", "Color+Brand.swift"],
]

GIF_RESOURCES = %w[
  CharacterHome.gif
  CharacterRest.gif
  CharacterRest2.gif
  CharacterRest3.gif
  CharacterResting1.gif
]

def find_file_ref(project, path_basename, preferred_group_path: nil)
  matches = project.files.select { |f| f.path == path_basename || f.path&.end_with?("/#{path_basename}") }
  return matches.first if matches.size <= 1

  if preferred_group_path
    preferred = matches.find { |f| f.real_path.to_s.include?(preferred_group_path) }
    return preferred if preferred
  end
  matches.first
end

project = Xcodeproj::Project.open(PROJECT_PATH.to_s)

if project.targets.any? { |t| t.name == CLIP_TARGET_NAME }
  puts "Target '#{CLIP_TARGET_NAME}' already exists — nothing to do."
  exit 0
end

main = project.targets.find { |t| t.name == MAIN_TARGET_NAME }
abort "Missing main target #{MAIN_TARGET_NAME}" unless main

# --- Create App Clip application target ---
clip = project.new_target(:application, CLIP_TARGET_NAME, :ios, DEPLOYMENT)
clip.product_type = "com.apple.product-type.application.on-demand-install-capable"
clip.product_reference.name = "#{CLIP_TARGET_NAME}.app"
clip.product_reference.path = "#{CLIP_TARGET_NAME}.app"

%w[Debug Release].each do |config_name|
  cfg = clip.build_configuration_list[config_name]
  next unless cfg

  cfg.build_settings["PRODUCT_BUNDLE_IDENTIFIER"] = CLIP_BUNDLE_ID
  cfg.build_settings["PRODUCT_NAME"] = "$(TARGET_NAME)"
  cfg.build_settings["INFOPLIST_FILE"] = "Clip/Info.plist"
  cfg.build_settings["CODE_SIGN_ENTITLEMENTS"] = "Clip/QuickSetClip.entitlements"
  cfg.build_settings["ASSETCATALOG_COMPILER_APPICON_NAME"] = "AppIcon"
  cfg.build_settings["SWIFT_VERSION"] = "5.0"
  cfg.build_settings["DEVELOPMENT_TEAM"] = TEAM
  cfg.build_settings["TARGETED_DEVICE_FAMILY"] = "1"
  cfg.build_settings["CODE_SIGN_STYLE"] = "Automatic"
  cfg.build_settings["CODE_SIGN_IDENTITY"] = "Apple Development"
  cfg.build_settings["SDKROOT"] = "iphoneos"
  cfg.build_settings["IPHONEOS_DEPLOYMENT_TARGET"] = DEPLOYMENT
  cfg.build_settings["CURRENT_PROJECT_VERSION"] = "2"
  cfg.build_settings["MARKETING_VERSION"] = "1.0"
  cfg.build_settings["LD_RUNPATH_SEARCH_PATHS"] = ["$(inherited)", "@executable_path/Frameworks"]
  cfg.build_settings["GENERATE_INFOPLIST_FILE"] = "NO"
  cfg.build_settings["SUPPORTED_PLATFORMS"] = "iphoneos iphonesimulator"
  cfg.build_settings["SUPPORTS_MACCATALYST"] = "NO"
end

# --- Groups ---
clip_group = project.main_group.find_subpath("Clip", true)
clip_group.set_source_tree("<group>")
clip_group.set_path("Clip")

# --- Clip-only Swift sources ---
CLIP_SWIFT.each do |name|
  ref = clip_group.new_reference(name)
  clip.source_build_phase.add_file_reference(ref)
end

# --- Shared sources (reuse existing file refs) ---
SHARED_SOURCES.each do |rel, basename|
  preferred = rel.split("/").first
  ref = find_file_ref(project, basename, preferred_group_path: preferred)
  abort "Missing shared file ref for #{rel}" unless ref
  clip.source_build_phase.add_file_reference(ref)
end

# --- Clip asset catalog ---
assets_ref = clip_group.new_reference("Assets.xcassets")
clip.resources_build_phase.add_file_reference(assets_ref)

# Info.plist + entitlements as file refs (not in build phases)
clip_group.new_reference("Info.plist")
clip_group.new_reference("QuickSetClip.entitlements")

# --- GIF resources (reuse App/CharacterArt refs) ---
GIF_RESOURCES.each do |gif|
  ref = find_file_ref(project, gif, preferred_group_path: "CharacterArt")
  abort "Missing GIF file ref for #{gif}" unless ref
  clip.resources_build_phase.add_file_reference(ref)
end

# --- Embed App Clips on QuickSet ---
main.add_dependency(clip)

embed = main.new_copy_files_build_phase("Embed App Clips")
embed.dst_subfolder_spec = "16" # Products Directory
embed.dst_path = "$(CONTENTS_FOLDER_PATH)/AppClips"
build_file = embed.add_file_reference(clip.product_reference)
build_file.settings = { "ATTRIBUTES" => ["RemoveHeadersOnCopy"] }

# --- Shared scheme ---
schemes_dir = PROJECT_PATH + "xcshareddata/xcschemes"
FileUtils.mkdir_p(schemes_dir.to_s)

scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(clip)
scheme.set_launch_target(clip)
scheme.save_as(PROJECT_PATH.to_s, CLIP_TARGET_NAME, true)

project.save
puts "Added target '#{CLIP_TARGET_NAME}' (#{CLIP_BUNDLE_ID}) and scheme."
puts "Embed App Clips phase wired into '#{MAIN_TARGET_NAME}'."
