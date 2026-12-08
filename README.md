# Offline Emergency Mesh Communication App (Android Prototype)

An offline peer-to-peer emergency SOS communication app built with **Flutter** and **Dart** for situations where mobile networks and internet connectivity fail.

## Project Status
> **Note:** This is currently an **Android-focused prototype (v1)**. iOS support is not available yet due to platform-level background/mesh networking differences and ongoing testing constraints.

## Key Features
* **1-Tap Emergency SOS:** Trigger distress alerts quickly with category and blood group details.
* **Automatic GPS Coordinates:** Attaches live latitude and longitude from the device's GPS sensor.
* **Offline Mesh Relay:** Forwards messages across nearby devices via Bluetooth / Wi-Fi Direct without internet.
* **Loop & Spam Control:** Uses TTL / hop-count limits and duplicate message checks to avoid broadcast storms.
* **Local Storage:** Saves emergency logs locally using SQLite (`DBHelper`).

## Tech Stack
* **Framework & Language:** Flutter, Dart
* **Packages:** `nearby_connections`, `geolocator`, `sqflite`, `permission_handler`, `flutter_local_notifications`, `shared_preferences`
* **Database:** SQLite

## Current Limitations & Future Scope
* Currently targeted/tested for **Android** devices; iOS support is pending.
* Multi-device real-world range, battery drain, and rescue gateway integration can be expanded further.

## How to Run (Android)
1. Clone or download this repository.
2. Open the project folder and run:
   ```bash
   flutter pub get
