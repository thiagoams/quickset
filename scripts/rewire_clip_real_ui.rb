#!/usr/bin/env ruby
# frozen_string_literal: true

# Rewires QuickSet Clip to use the real session UI + Clip-only stubs.
require "xcodeproj"
require "pathname"

ROOT = Pathname.new(__dir__).parent.expand_path
PROJECT_PATH = ROOT + "QuickSet Watch.xcodeproj"
CLIP_TARGET_NAME = "QuickSet Clip"

project = Xcodeproj::Project.open(PROJECT_PATH.to_s)
clip = project.targets.find { |t| t.name == CLIP_TARGET_NAME }
abort "Missing target #{CLIP_TARGET_NAME}" unless clip

def find_file_ref(project, basename, preferred: nil)
  matches = project.files.select { |f| f.path == basename || f.path&.end_with?("/#{basename}") }
  return matches.first if matches.size <= 1
  if preferred
    preferred_match = matches.find { |f| f.real_path.to_s.include?(preferred) }
    return preferred_match if preferred_match
  end
  matches.first
end

def ensure_source(clip, ref)
  return unless ref
  already = clip.source_build_phase.files.any? { |bf| bf.file_ref == ref }
  clip.source_build_phase.add_file_reference(ref) unless already
end

def ensure_resource(clip, ref)
  return unless ref
  already = clip.resources_build_phase.files.any? { |bf| bf.file_ref == ref }
  clip.resources_build_phase.add_file_reference(ref) unless already
end

def remove_source_named(clip, basename)
  clip.source_build_phase.files.each do |bf|
    next unless bf.file_ref&.path&.end_with?(basename) || bf.file_ref&.path == basename
    clip.source_build_phase.remove_build_file(bf)
  end
end

clip_group = project.main_group.find_subpath("Clip", true)
clip_group.set_source_tree("<group>")
clip_group.set_path("Clip")

# --- Remove lite redesign sources from Clip target ---
%w[
  ClipSessionView.swift
  ClipCharacter.swift
  ClipFinishView.swift
  ClipSessionStore.swift
  ClipPreferenceShim.swift
].each { |name| remove_source_named(clip, name) }

# --- Ensure Clip host + stubs are in Clip group / sources ---
clip_only_sources = %w[
  ClipApp.swift
  ClipDemoRoutine.swift
  PhoneSyncServiceStub.swift
  HealthKitManagerStub.swift
  LiveActivityStub.swift
  NumberPadTextFieldStub.swift
  ClipWorkoutMusicShare.swift
]

clip_only_sources.each do |name|
  ref = clip_group.files.find { |f| f.path == name } || project.files.find { |f| f.path == name }
  unless ref
    ref = clip_group.new_reference(name)
  end
  ensure_source(clip, ref)
end

# --- Shared main-app UI / model sources ---
shared_sources = [
  ["App/Models.swift", "Models.swift", "App"],
  ["App/RestTimerManager.swift", "RestTimerManager.swift", "App"],
  ["Watch/Color+Brand.swift", "Color+Brand.swift", "Watch"],
  ["App/AppPreferences.swift", "AppPreferences.swift", "App"],
  ["App/WorkoutStore.swift", "WorkoutStore.swift", "App"],
  ["App/WorkoutSessionView.swift", "WorkoutSessionView.swift", "App"],
  ["App/FocusedWorkoutChrome.swift", "FocusedWorkoutChrome.swift", "App"],
  ["App/CharacterCard.swift", "CharacterCard.swift", "App"],
  ["App/WorkoutCelebration.swift", "WorkoutCelebration.swift", "App"],
  ["App/QSGlassButton.swift", "QSGlassButton.swift", "App"],
  ["App/RoutineFormView.swift", "RoutineFormView.swift", "App"],
  ["App/iCloudSync.swift", "iCloudSync.swift", "App"],
]

shared_sources.each do |_rel, basename, preferred|
  ref = find_file_ref(project, basename, preferred: preferred)
  abort "Missing shared file #{basename}" unless ref
  ensure_source(clip, ref)
end

# --- GIF resources ---
%w[
  CharacterHome.gif
  CharacterRest.gif
  CharacterRest2.gif
  CharacterRest3.gif
  CharacterResting1.gif
  CharacterSession0.gif
].each do |gif|
  ref = find_file_ref(project, gif, preferred: "CharacterArt")
  abort "Missing GIF #{gif}" unless ref
  ensure_resource(clip, ref)
end

# Assets catalog already referenced; ensure it stays
assets = clip_group.files.find { |f| f.path == "Assets.xcassets" } ||
         project.files.find { |f| f.path == "Assets.xcassets" && f.real_path.to_s.include?("/Clip/") }
unless assets
  assets = clip_group.new_reference("Assets.xcassets")
end
ensure_resource(clip, assets)

project.save
puts "Rewired #{CLIP_TARGET_NAME} to real session UI + stubs."
