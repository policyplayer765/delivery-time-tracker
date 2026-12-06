# Delivery Time Tracker

An iOS app (SwiftUI, Core Data, CoreLocation, Google Maps Distance Matrix) I built in fall 2024 for my own night delivery route. It turned a shift manifest into a timed plan I could trust, so I could set every stop's delivery time and earn the weekly on-time bonus.

## The problem

Each night I had a manifest of 5 to 12 or more stops (restaurants such as Wendy's, Panera, Einstein Bagels and Papa Murphy's), each with a case count. To get the on-time bonus I had to arrive within one hour before or after the time set for each stop. Setting those times by guesswork didn't work: drive times change, and unload time depends on how many cases are going in and on the store itself.

## What the app does

**1. Takes the night's manifest.** I paste the whole manifest in one go (store, address and case count per stop), or add stops one by one from a list of saved stores and addresses. Store-name variants are normalised ("panera bread" becomes Panera). Routes can be saved by route number and reloaded on later nights.

**2. Builds the timeline from my departure time.** I set when I leave (or pick a quick option like "in 15 minutes"). For each stop in order, the app:
- asks Google Maps for the real drive time from the previous stop, at the time I'll actually be driving it;
- adds that drive time to get my arrival time at the stop;
- predicts how long the unload will take there;
- departs from that stop at arrival plus unload time, and carries that forward to the next stop.

That gives an expected arrival time and stop duration for every stop on the route, which is what I used to set each stop's delivery window.

**3. Predicts unload time from my own history, getting sharper per address.**
- Unload time is modelled as minutes per case multiplied by that stop's case count.
- When I have 3 or more completed deliveries at that exact address, it uses that address's own minutes-per-case rate, because every location is different: some are faster, some slower (loading dock, walk-in cooler, staff).
- With fewer than 3, it falls back to the average minutes-per-case across all my deliveries to that store brand (for example, every Wendy's).
- With no history at all, it uses a 15-minute default.

So the predictions start generic and become location-specific as the data comes in.

**4. Records the real times itself during the shift.**
- GPS tracking starts the stop timer automatically when I'm within about 250 feet of the stop.
- It marks the stop complete once I've been there at least 5 minutes and driven off.
- Stops can also be started and finished by hand. Voice announcements ("Leaving Panera") keep my eyes on the road.
- Every completed stop (address, store, cases, start and end time) is saved to Core Data and feeds the predictions in step 3.

**5. Keeps a saved-stores list** of names and addresses for fast entry, plus a debug log file for diagnosing issues in the field.

## Code

| Path | What it is |
| --- | --- |
| `DeliveryTimeTracker/ContentView.swift` | The app, about 1,900 lines: manifest input, timeline generation (`generateExpectedTimes`), the unload-time model (`getEstimatedServiceTime`), GPS stop detection (`evaluateProximity`), the voice, and the saved stores/routes |
| `DeliveryTimeTracker/DeliveryTimeTracker.xcdatamodeld` | Core Data model: store, address, case count, start/end time, route number, completion |
| `DeliveryTimeTracker/Persistence.swift` | Core Data stack |
| `v2/` | A smaller rewrite I started in September 2024 |
| `app_description.txt` | My original spec for the app |
| `*.txt` in the root | Dated snapshots of `ContentView.swift`, named for the state of the build at the time (e.g. `11:3 no crash, rout enumber working`). This is my development log from building it in the evenings between shifts |

## Running it

Open `DeliveryTimeTracker.xcodeproj` in Xcode and run on an iPhone. Put a Google Maps Distance Matrix API key in place of `YOUR_GOOGLE_MAPS_API_KEY` in `ContentView.swift`. The app needs location permission for automatic stop timing.

## History

The first commit is the original from 8 September 2024. The later commits are the work through November 2024, dated from the files' own modified times.
