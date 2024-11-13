# Delivery Time Tracker

An iOS app (SwiftUI + Core Data) I built in September–November 2024 to plan and track a delivery driver's shift.

## What it does

- Add the stops (store name + address) for a shift and set a dispatch time.
- Generates the expected travel time and arrival time for each stop on the route, using the Google Maps Distance Matrix API.
- Saves stores so they can be reused, and lists them in a Saved Stores screen where they can be viewed or deleted.
- Lets you delete or clear stops, and view details for each delivery.
- Persists stops and stores locally with Core Data, so data survives between sessions.
- Writes a custom debug log (print output and errors) to a local file for later inspection.

## Layout

| Path | What it is |
| --- | --- |
| `DeliveryTimeTracker/` | App source: `ContentView.swift` (UI and route logic), `Persistence.swift` (Core Data stack), the data model, app entry point |
| `DeliveryTimeTracker.xcodeproj/` | Xcode project |
| `DeliveryTimeTrackerTests/`, `DeliveryTimeTrackerUITests/` | Test targets |
| `v2/` | `DeliveryTimeTrackerV2`, a smaller rewrite started in September 2024 |
| `app_description.txt` | My original description of the app |
| `*.txt` (e.g. `11:3 no crash, rout enumber working.txt`) | Dated snapshots of `ContentView.swift` with a note in the file name on the state of the app at that moment, kept as a development log |

## Running it

Open `DeliveryTimeTracker.xcodeproj` in Xcode and run on an iPhone or simulator. Arrival times need a Google Maps Distance Matrix API key set in `ContentView.swift`.

## History

The first commit is the original one from 8 September 2024. The later commits add the work done through November 2024, dated by when each file was last modified.
