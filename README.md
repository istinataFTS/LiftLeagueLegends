# LiftLeagueLegends 💪

LiftLeagueLegends is a cross-platform Flutter-based mobile application built to help users track workouts, meals, nutrition, and personal fitness goals in one place.

The project is designed around a clean feature-based structure, scalable architecture, and a cloud-backed data model that uses Supabase as the primary backend while still supporting offline usage.

## Project Overview

LiftLeagueLegends is making sure recording workouts and nutrition is effortless and easy to maintain day by day.

Users can log workouts, record meals, monitor nutrition, create/remove/edit exercises and meals, track progress, and set personal targets for training and nutrition.

## Platform Support

- **Android** – shipping. Full Gradle/Kotlin/AndroidManifest setup; built and tested in CI.
- **iOS** – not buildable yet. The cross-platform Dart code is iOS-ready, but the Xcode project, Podfile, and asset catalog still need to be scaffolded.

## Technologies Used

- Flutter – cross-platform framework for building the mobile app
- Dart – primary programming language
- flutter_bloc – state management
- sqflite – local database support (offline-first, source of truth synced from Supabase)
- Supabase – primary backend for authenticated users (Auth, Database)
- get_it – dependency injection
- dartz – functional programming utilities
- connectivity_plus – network connectivity detection
- Equatable – simpler state and entity comparisons

## Features

- ✅ Workout logging
- ✅ Meal logging
- ✅ Macro tracking
- ✅ Exercise library management
- ✅ Meal library management
- ✅ History and progress tracking
- ✅ Profile and app session support
- ✅ Supabase-powered synchronization for authenticated users
- ✅ Offline fallback support when internet connection is unavailable

## Main App Sections

- Home – overview of progress and fitness activity
- Log – log exercises, meals, and macros
- History – review past activity and tracking data
- Library – manage reusable exercises and meals
- Profile – user and app-related information
- Settings – app preferences

## Voice Assistant (paused)

An AI voice assistant shipped earlier and was removed in August 2026 (PRs #204–#208), along with its packages, permissions and server functions. It may return. The last working version is tagged `voice-frozen`.

## Planned Features
- Deeper AI integration for personalized workout and nutrition recommendations
- Push notifications for goal reminders and training streaks
- Social features for sharing progress and competing with friends
- Full iOS support (Xcode project, icons, and CI build)
